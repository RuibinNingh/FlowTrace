"""AI tools over real HTTP requests against committed synthetic ledgers."""

import json
import logging
import threading
import time
from contextlib import contextmanager
from pathlib import Path
from uuid import UUID, uuid4

import httpx
import pytest
import uvicorn
from ai_helpers import application, applied, bill, call, category, code, make_key, rpc, tag, tools
from sqlalchemy.orm import Session
from sync.helpers import account, actor, money, revoke, share

from flowtrace_server.ai_access import endpoint, reading
from flowtrace_server.ai_access.tools import TOOLS
from flowtrace_server.auth.models import UserSession
from flowtrace_server.auth.service import now
from flowtrace_server.sync.models import SyncEntity

pytestmark = pytest.mark.postgres
CASES = json.loads(
    (Path(__file__).resolve().parents[3] / "contracts/fixtures/search/cases.json").read_text(
        "utf-8"
    )
)
READ_TOOLS = {
    "list_books",
    "list_catalog",
    "search_bills",
    "get_bill",
    "get_report",
    "list_budgets",
}
ASSET_TOOLS = {"list_accounts", "list_rates", "get_asset_overview", "get_asset_history"}


def test_tool_list_follows_the_permissions(client, postgres_engine):
    owner = actor(postgres_engine)
    read, _ = make_key(postgres_engine, owner)
    both, _ = make_key(postgres_engine, owner, ("bills.read", "assets.read"))
    listed = tools(client, read)
    assert set(listed) == READ_TOOLS
    assert set(tools(client, both)) == READ_TOOLS | ASSET_TOOLS
    assert {
        name for name, tool in TOOLS.items() if tool.permission in {"bills.read", "assets.read"}
    } == (READ_TOOLS | ASSET_TOOLS)
    assert all(tool["annotations"]["readOnlyHint"] for tool in listed.values())
    for name in sorted(ASSET_TOOLS):
        assert code(call(client, read, name)) == "tool_unavailable"
    assert code(call(client, read, "no_such_tool")) == "tool_unavailable"


def test_a_key_sees_only_its_books(client, postgres_engine):
    owner, other = actor(postgres_engine), actor(postgres_engine)
    hidden = bill(postgres_engine, other, note="别人的账单")
    share(postgres_engine, other, owner, "viewer")
    limited, _ = make_key(postgres_engine, owner, books=[owner.book_id])
    everything, _ = make_key(postgres_engine, owner)

    assert [b["id"] for b in call(client, limited, "list_books")["books"]] == [str(owner.book_id)]
    books = {b["id"]: b["role"] for b in call(client, everything, "list_books")["books"]}
    assert books == {str(owner.book_id): "owner", str(other.book_id): "viewer"}

    # A real but excluded book answers exactly like one that does not exist.
    for book in (str(other.book_id), str(uuid4())):
        for name, extra in (
            ("list_catalog", {}),
            ("list_budgets", {}),
            ("get_report", {"from_date": "2026-10-01", "to_date": "2026-10-31"}),
        ):
            assert code(call(client, limited, name, book_id=book, **extra)) == "scope_forbidden"
        assert code(call(client, limited, "search_bills", book_ids=[book])) == "scope_forbidden"
    assert code(call(client, limited, "get_bill", bill_id=hidden)) == "not_found"
    assert code(call(client, limited, "get_bill", bill_id=str(uuid4()))) == "not_found"
    assert call(client, limited, "search_bills", text="别人的")["total_count"] == 0
    assert call(client, everything, "search_bills", text="别人的")["total_count"] == 1

    # Losing membership takes effect on the next request.
    revoke(postgres_engine, other, owner)
    assert code(call(client, everything, "get_bill", bill_id=hidden)) == "not_found"
    assert call(client, everything, "search_bills", text="别人的")["total_count"] == 0


def test_accounts_are_hidden_without_the_asset_permission(client, postgres_engine):
    owner = actor(postgres_engine)
    cash = account(postgres_engine, owner)
    identifier = bill(postgres_engine, owner, account_id=cash, amount="1234", note="午饭")
    read, _ = make_key(postgres_engine, owner)
    both, _ = make_key(postgres_engine, owner, ("bills.read", "assets.read"))
    assert call(client, read, "get_bill", bill_id=identifier)["bill"]["accounts"] == [
        {"role": "account", "linked": True}
    ]
    assert call(client, both, "get_bill", bill_id=identifier)["bill"]["accounts"] == [
        {"role": "account", "linked": True, "id": str(cash), "name": "合成账户"}
    ]
    # Nor can the account name be confirmed by searching for it.
    assert call(client, read, "search_bills", text="合成账户")["total_count"] == 0
    assert call(client, both, "search_bills", text="合成账户")["total_count"] == 1
    accounts = call(client, both, "list_accounts")["accounts"]
    assert [(a["id"], a["balance"]) for a in accounts] == [
        (str(cash), {"amount": "987.66", "currency": "CNY"})
    ]
    overview = call(client, both, "get_asset_overview")
    assert overview["available"] and overview["accounts"][0]["value_in_currency"] == "987.66"


def test_another_members_private_account_is_never_named(client, postgres_engine):
    owner, member = actor(postgres_engine), actor(postgres_engine)
    share(postgres_engine, owner, member)
    cash = account(postgres_engine, owner)
    identifier = bill(postgres_engine, owner, account_id=cash)
    key, _ = make_key(postgres_engine, member, ("bills.read", "assets.read"))
    found = call(client, key, "get_bill", bill_id=identifier)["bill"]
    assert found["accounts"] == [{"role": "account", "linked": True}]
    assert call(client, key, "search_bills", text="合成账户")["total_count"] == 0
    assert call(client, key, "list_accounts")["accounts"] == []


def test_search_filters_totals_and_pages(client, postgres_engine):
    owner = actor(postgres_engine)
    food = category(postgres_engine, owner, "餐饮")
    lunch = category(postgres_engine, owner, "午餐", food)
    trip, work = tag(postgres_engine, owner, "出差"), tag(postgres_engine, owner, "工作")
    first = bill(
        postgres_engine,
        owner,
        amount="12800",
        category_id=lunch,
        tag_ids=[trip, work],
        note="客户午饭\n3 号楼",
        business_date="2026-11-05",
    )
    second = bill(
        postgres_engine,
        owner,
        amount="10000",
        category_id=food,
        tag_ids=[trip],
        business_date="2026-11-30",
    )
    third = bill(postgres_engine, owner, amount="500", business_date="2026-12-01", note="地铁")
    key, _ = make_key(postgres_engine, owner)

    def ids(**arguments):
        return [b["id"] for b in call(client, key, "search_bills", **arguments)["bills"]]

    assert ids() == [third, second, first]
    assert ids(from_date="2026-11-05", to_date="2026-11-30") == [second, first]
    assert ids(category_ids=[food]) == [second, first]
    assert ids(tag_ids=[trip, work]) == [first]
    assert ids(min_amount="100", max_amount="100.00") == [second]
    assert ids(text="午饭 餐饮") == [first]
    assert ids(types=["income"]) == []
    page = call(client, key, "search_bills", limit=2)
    assert page["total_count"] == 3 and page["next_offset"] == 2
    assert page["totals"] == [
        {"currency": "CNY", "type": "expense", "count": 3, "amount": "233.00"}
    ]
    rest = call(client, key, "search_bills", limit=2, offset=2)
    assert [b["id"] for b in rest["bills"]] == [first] and rest["next_offset"] is None
    detail = rest["bills"][0]
    assert detail["note"] == "客户午饭\n3 号楼"
    assert detail["category"]["name"] == "餐饮 / 午餐"
    assert detail["money"] == {"amount": "128.00", "currency": "CNY"}

    report = call(
        client,
        key,
        "get_report",
        book_id=str(owner.book_id),
        from_date="2026-11-01",
        to_date="2026-11-30",
    )
    assert report["available"] and report["totals"]["expense"] == "228.00"
    assert [(c["name"], c["amount"]) for c in report["expense_by_category"]] == [
        ("午餐", "128.00"),
        ("餐饮", "100.00"),
    ]


def test_server_search_agrees_with_the_shared_cases(client, postgres_engine):
    owner = actor(postgres_engine)
    names = CASES["vocabulary"]
    ids = {"a-hidden": None}
    for item in names["categories"]:
        ids[item["id"]] = category(postgres_engine, owner, item["name"], ids.get(item["parent_id"]))
    # The app forbids duplicate names in one book only on screen, not in the data.
    for item in names["tags"]:
        ids[item["id"]] = tag(postgres_engine, owner, item["name"])
    for item in names["accounts"]:
        ids[item["id"]] = applied(
            postgres_engine,
            owner,
            "account",
            {
                "name": item["name"],
                "kind": "cash",
                "opening": money("0"),
                "include_in_net_assets": True,
                "hidden": False,
            },
            scope=owner.principal.user_id,
        )
    bills = {}
    for item in CASES["bills"]:
        if item["bill_type"] not in {"expense"}:
            continue
        linked = [ids[key] for key in item["account_ids"] if ids[key]]
        bills[
            bill(
                postgres_engine,
                owner,
                money=money(item["amount_minor"], item["currency"], item["currency_scale"]),
                account_id=linked[0] if linked else None,
                category_id=ids[item["category_id"]],
                tag_ids=[ids[key] for key in item["tag_ids"]],
                note=item["note"],
                business_date=item["business_date"],
                **(
                    {}
                    if item["currency"] == "CNY"
                    else {
                        "reporting": {
                            "rate": "7",
                            "rate_date": item["business_date"],
                            "rate_source": "manual",
                            "report_currency": "CNY",
                            "report_scale": 2,
                            "report_amount_minor": str(int(item["amount_minor"]) * 7),
                        }
                    }
                ),
            )
        ] = item["id"]
    key, _ = make_key(postgres_engine, owner, ("bills.read", "assets.read"))
    checked = 0
    for case in CASES["match"]:
        if case["conditions"] or not case["text"]:
            continue
        found = call(client, key, "search_bills", text=case["text"])["bills"]
        expected = set(case["expect"]) & set(bills.values())
        assert {bills[item["id"]] for item in found} == expected, case
        checked += 1
    assert checked >= 10


@pytest.mark.parametrize(
    ("name", "arguments", "expected"),
    [
        ("search_bills", {"from_date": "2026-02-30"}, "date_invalid"),
        ("search_bills", {"from_date": "2026-03-02", "to_date": "2026-03-01"}, "date_invalid"),
        ("search_bills", {"min_amount": "2", "max_amount": "1"}, "amount_invalid"),
        ("search_bills", {"min_amount": "1.234"}, "amount_invalid"),
        ("search_bills", {"min_amount": "1e3"}, "arguments_invalid"),
        ("search_bills", {"limit": 1000}, "arguments_invalid"),
        ("search_bills", {"unknown": "SECRET-VALUE"}, "arguments_invalid"),
        ("get_bill", {"bill_id": "nonsense"}, "arguments_invalid"),
        ("get_bill", {}, "arguments_invalid"),
    ],
)
def test_bad_arguments_are_explained(client, postgres_engine, name, arguments, expected):
    key, _ = make_key(postgres_engine, actor(postgres_engine))
    value = call(client, key, name, **arguments)
    assert code(value) == expected and value["error"]["message"]
    assert "SECRET-VALUE" not in json.dumps(value)


def test_missing_wrong_revoked_and_app_credentials(client, postgres_engine):
    owner = actor(postgres_engine)
    key, record_id = make_key(postgres_engine, owner)
    assert tools(client, key)
    for raw in ("ftk_wrong", owner.token):
        response = rpc(client, raw, "tools/list")
        assert response.status_code == 401
        assert response.headers["www-authenticate"] == "Bearer"
    assert client.post("/mcp", json={}).status_code == 401
    with Session(postgres_engine) as session:
        session.get(UserSession, record_id).revoked_at = now()
        session.commit()
    assert rpc(client, key, "tools/list").status_code == 401


def test_other_methods_and_foreign_web_origins_are_refused(client, postgres_engine):
    key, _ = make_key(postgres_engine, actor(postgres_engine))
    headers = {"authorization": f"Bearer {key}", "accept": "text/event-stream"}
    assert client.get("/mcp", headers=headers).status_code == 405
    assert rpc(client, key, "tools/list", origin="https://evil.example").status_code == 403
    assert rpc(client, key, "tools/list", host="evil.example").status_code == 400
    for method in ("resources/list", "prompts/list"):
        assert "error" in rpc(client, key, method).json()


def test_limits_apply_to_one_key_or_address(client, postgres_engine, fresh_limits, monkeypatch):
    owner = actor(postgres_engine)
    first, _ = make_key(postgres_engine, owner)
    second, _ = make_key(postgres_engine, owner)
    monkeypatch.setattr(fresh_limits.requests, "limit", 2)
    monkeypatch.setattr(fresh_limits.failures, "limit", 2)
    assert [rpc(client, first, "tools/list").status_code for _ in range(3)] == [200, 200, 429]
    assert rpc(client, second, "tools/list").status_code == 200
    codes = [rpc(client, "ftk_wrong", "tools/list").status_code for _ in range(3)]
    assert codes == [401, 401, 429]
    # A valid key from the same address keeps working.
    assert rpc(client, second, "tools/list").status_code == 200


def test_window_forgets_after_a_minute():
    stamp = [0.0]
    window = endpoint.Window(1, clock=lambda: stamp[0])
    assert window.allow("a") and not window.allow("a") and window.allow("b")
    stamp[0] = 60.0
    assert window.allow("a")


def test_scan_limit_reports_instead_of_returning_a_part(client, postgres_engine, monkeypatch):
    owner = actor(postgres_engine)
    for _ in range(2):
        bill(postgres_engine, owner)
    key, _ = make_key(postgres_engine, owner)
    monkeypatch.setattr(reading, "MAX_SCANNED_BILLS", 1)
    assert code(call(client, key, "search_bills")) == "search_limit"


def test_logs_name_the_tool_but_nothing_private(client, postgres_engine, monkeypatch):
    owner = actor(postgres_engine)
    bill(postgres_engine, owner, note="机密备注", amount="987654")
    key, _ = make_key(postgres_engine, owner)
    lines = []

    class Capture(logging.Handler):
        def emit(self, record):
            from flowtrace_server.diagnostics import safe_payload

            lines.append(json.dumps(safe_payload(getattr(record, "safe_fields", {}))))
            lines.append(record.getMessage())

    handler = Capture()
    loggers = [logging.getLogger("flowtrace"), logging.getLogger()]
    for logger in loggers:
        logger.addHandler(handler)
    try:
        assert call(client, key, "search_bills", text="机密备注")["total_count"] == 1
        call(client, key, "不存在的工具")

        def broken(*_, **__):
            raise RuntimeError("机密备注")

        monkeypatch.setattr(reading, "_snapshot", broken)
        assert code(call(client, key, "list_books")) == "internal_error"
    finally:
        for logger in loggers:
            logger.removeHandler(handler)
    text = "\n".join(lines)
    assert '"tool": "search_bills"' in text and '"route": "/mcp"' in text
    for private in ("机密备注", "\\u673a", "9876", key, key[4:], "不存在的工具"):
        assert private not in text


@contextmanager
def served(app):
    server = uvicorn.Server(uvicorn.Config(app, host="127.0.0.1", port=0, log_level="critical"))
    thread = threading.Thread(target=server.run, daemon=True)
    thread.start()
    try:
        deadline = time.monotonic() + 15
        while not server.started and time.monotonic() < deadline:
            time.sleep(0.05)
        assert server.started
        yield f"http://127.0.0.1:{server.servers[0].sockets[0].getsockname()[1]}/mcp"
    finally:
        server.should_exit = True
        thread.join(15)


@pytest.mark.parametrize("mode", ["auto", "legacy"])
def test_official_client_connects_over_a_real_socket(postgres_engine, mode):
    import anyio
    from mcp.client.client import Client
    from mcp.client.streamable_http import streamable_http_client
    from mcp.shared._httpx_utils import create_mcp_http_client

    owner = actor(postgres_engine)
    identifier = bill(postgres_engine, owner, note="真实客户端")
    key, _ = make_key(postgres_engine, owner)

    async def talk(url):
        async with create_mcp_http_client(headers={"authorization": f"Bearer {key}"}) as http:
            async with Client(streamable_http_client(url, http_client=http), mode=mode) as mcp:
                listed = await mcp.list_tools()
                result = await mcp.call_tool("search_bills", {"text": "真实客户端"})
                return {tool.name for tool in listed.tools}, result.structured_content

    with served(application(postgres_engine)) as url:
        names, value = anyio.run(talk, url)
    assert names == READ_TOOLS
    assert [item["id"] for item in value["bills"]] == [identifier]


def test_official_client_records_edits_deletes_and_undoes(postgres_engine):
    import anyio
    from mcp.client.client import Client
    from mcp.client.streamable_http import streamable_http_client
    from mcp.shared._httpx_utils import create_mcp_http_client

    owner = actor(postgres_engine)
    cash = account(postgres_engine, owner)
    permissions = ("bills.read", "assets.read", "bills.write", "delete")
    key, _ = make_key(postgres_engine, owner, permissions)

    async def talk(url):
        async with create_mcp_http_client(headers={"authorization": f"Bearer {key}"}) as http:
            async with Client(streamable_http_client(url, http_client=http)) as mcp:

                async def use(name, **arguments):
                    result = await mcp.call_tool(name, arguments)
                    assert not result.is_error, result.structured_content
                    return result.structured_content

                async def balance():
                    return (await use("list_accounts"))["accounts"][0]["balance"]["amount"]

                book = (await use("list_books"))["books"][0]
                made = await use(
                    "create_bills",
                    request_id=str(uuid4()),
                    book_id=book["id"],
                    bills=[
                        {
                            "type": "expense",
                            "amount": "25",
                            "date": book["today"],
                            "account_id": str(cash),
                            "note": "晚饭",
                        }
                    ],
                )
                seen = [await balance()]
                found = (await use("search_bills", text="晚饭"))["bills"][0]
                await use(
                    "update_bills",
                    request_id=str(uuid4()),
                    bills=[{"bill_id": found["id"], "revision": found["revision"], "amount": "30"}],
                )
                seen.append(await balance())
                found = (await use("get_bill", bill_id=found["id"]))["bill"]
                gone = await use(
                    "delete_items",
                    request_id=str(uuid4()),
                    items=[{"type": "bill", "id": found["id"], "revision": found["revision"]}],
                )
                seen.append(await balance())
                return made, gone, seen

    with served(application(postgres_engine)) as url:
        made, gone, seen = anyio.run(talk, url)
        assert seen == ["975.00", "970.00", "1000.00"] and made["results"][0]["id"]
        # The user undoes the deletion from the app, on the same running server.
        response = httpx.post(
            url.removesuffix("/mcp") + f"/api/v1/ai-changes/{gone['change_id']}/undo",
            headers={"authorization": f"Bearer {owner.token}"},
        )
        assert response.json()["undone"], response.text
    with Session(postgres_engine) as session:
        assert session.get(SyncEntity, cash).balance_minor == 97000


def test_reading_changes_nothing(client, postgres_engine):
    owner = actor(postgres_engine)
    identifier = bill(postgres_engine, owner)
    key, _ = make_key(postgres_engine, owner, ("bills.read", "assets.read"))

    def state():
        with Session(postgres_engine) as session:
            row = session.get(SyncEntity, UUID(identifier))
            return row.revision, row.updated_at, row.payload

    before = state()
    call(client, key, "search_bills")
    call(client, key, "get_bill", bill_id=identifier)
    call(client, key, "get_asset_overview")
    assert state() == before
