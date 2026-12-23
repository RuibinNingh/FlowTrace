"""AI writes, their log and undo, checked against balances and stored content."""

import itertools
from datetime import timedelta
from uuid import UUID, uuid4

import pytest
from ai_helpers import bill, call, category, code, make_key, tag
from sqlalchemy import func, select
from sqlalchemy.orm import Session
from sync.helpers import account, actor, expense, operation, push, revoke, share

from flowtrace_server.ai_access import writing
from flowtrace_server.ai_access.messages import explain
from flowtrace_server.ai_access.models import AiChange, AiChangeItem
from flowtrace_server.ai_access.tools import TOOLS
from flowtrace_server.auth.service import now
from flowtrace_server.sync.models import LedgerEntry, SyncClient, SyncEntity

pytestmark = pytest.mark.postgres
DAILY = ("bills.read", "assets.read", "bills.write", "catalog.write")
ALL = (*DAILY, "delete")


def rid():
    return str(uuid4())


def state(engine, *scopes):
    """Stored content, balances and postings of whole scopes; ignores revisions."""
    with Session(engine) as session:
        rows = session.scalars(select(SyncEntity).where(SyncEntity.scope_id.in_(scopes)))
        return {
            str(row.id): (row.payload, row.balance_minor) for row in rows if not row.deleted
        }, session.scalar(
            select(func.count()).select_from(LedgerEntry).where(LedgerEntry.book_id.in_(scopes))
        )


def scopes(owner):
    return owner.book_id, owner.principal.user_id


def row(engine, identifier):
    with Session(engine) as session:
        return session.get(SyncEntity, UUID(str(identifier)))


def balance(engine, identifier):
    return row(engine, identifier).balance_minor


def create(client, key, owner, *bills, request_id=None, **extra):
    return call(
        client,
        key,
        "create_bills",
        request_id=request_id or rid(),
        book_id=str(owner.book_id),
        bills=[{"type": "expense", "amount": "10", "date": "2026-12-01", **item} for item in bills],
        **extra,
    )


def update(client, key, identifier, revision, request_id=None, **changes):
    return call(
        client,
        key,
        "update_bills",
        request_id=request_id or rid(),
        bills=[{"bill_id": str(identifier), "revision": str(revision), **changes}],
    )


def remove(client, key, *items):
    return call(
        client,
        key,
        "delete_items",
        request_id=rid(),
        items=[{"type": kind, "id": str(i), "revision": str(r)} for kind, i, r in items],
    )


def undo(client, key, value):
    return call(client, key, "undo_change", change_id=value["change_id"])


def first(value):
    assert value["results"][0]["status"] == "applied", value
    return value["results"][0]["id"]


def app_undo(client, owner, change_id):
    response = client.post(
        f"/api/v1/ai-changes/{change_id}/undo", headers={"authorization": f"Bearer {owner.token}"}
    )
    assert response.status_code == 200, response.text
    return response.json()


def test_create_edit_delete_and_undo_restore_every_balance(client, postgres_engine):
    owner = actor(postgres_engine)
    cash = account(postgres_engine, owner)
    food = category(postgres_engine, owner, "餐饮")
    trip = tag(postgres_engine, owner, "出差")
    key, _ = make_key(postgres_engine, owner, ALL)
    empty = state(postgres_engine, *scopes(owner))

    made = create(
        client,
        key,
        owner,
        {
            "amount": "23.50",
            "account_id": str(cash),
            "category_id": food,
            "tag_ids": [trip],
            "note": "午饭\n两个人",
            "time": "12:30",
        },
    )
    identifier = first(made)
    assert balance(postgres_engine, cash) == 100000 - 2350
    stored = row(postgres_engine, identifier).payload
    assert stored["occurred_at"] == "2026-12-01T04:30:00Z" and stored["note"] == "午饭\n两个人"
    created = state(postgres_engine, *scopes(owner))

    changed = update(client, key, identifier, 1, amount="30", date="2026-12-02", tag_ids=None)
    first(changed)
    stored = row(postgres_engine, identifier).payload
    assert balance(postgres_engine, cash) == 100000 - 3000
    assert stored["tag_ids"] == [] and stored["note"] == "午饭\n两个人"
    assert stored["occurred_at"] == "2026-12-02T04:30:00Z"
    edited = state(postgres_engine, *scopes(owner))

    gone = remove(client, key, ("bill", identifier, changed["results"][0]["revision"]))
    assert balance(postgres_engine, cash) == 100000
    assert undo(client, key, gone)["undone"]
    restored = state(postgres_engine, *scopes(owner))
    # The same content and balance under a new identifier.
    assert sorted(map(str, restored[0].values())) == sorted(map(str, edited[0].values()))
    assert identifier not in restored[0]
    # Earlier changes follow the restored bill.
    assert undo(client, key, changed)["undone"]
    after = state(postgres_engine, *scopes(owner))
    assert sorted(map(str, after[0].values())) == sorted(map(str, created[0].values()))
    assert undo(client, key, made)["undone"]
    assert state(postgres_engine, *scopes(owner)) == empty
    # Undoing again changes nothing.
    assert undo(client, key, made)["undone"]
    assert state(postgres_engine, *scopes(owner)) == empty


def test_repeating_a_request_never_writes_twice(client, postgres_engine):
    owner = actor(postgres_engine)
    cash = account(postgres_engine, owner)
    key, _ = make_key(postgres_engine, owner, ALL)
    request = rid()
    bills = [{"account_id": str(cash)}, {"account_id": str(cash), "amount": "5"}]
    one = create(client, key, owner, *bills, request_id=request)
    two = create(client, key, owner, *bills, request_id=request)
    assert [r["id"] for r in one["results"]] == [r["id"] for r in two["results"]]
    assert two["change_id"] == one["change_id"] and all(r["repeated"] for r in two["results"])
    assert balance(postgres_engine, cash) == 100000 - 1500
    other = create(client, key, owner, {"amount": "7"}, request_id=request)
    assert code(other) == "request_id_reused"
    # An update repeated after it succeeded is not a conflict.
    request = rid()
    identifier = one["results"][0]["id"]
    first(update(client, key, identifier, 1, request, note="改过"))
    again = update(client, key, identifier, 1, request, note="改过")
    assert first(again) == identifier and again["results"][0]["repeated"]
    # A rejected request may be corrected under the same identifier.
    request = rid()
    assert code(update(client, key, identifier, 1, request, note="又改")) == "revision_conflict"
    assert first(update(client, key, identifier, 2, request, note="又改")) == identifier


def test_a_bad_item_stops_the_whole_request_before_writing(client, postgres_engine):
    owner = actor(postgres_engine)
    key, _ = make_key(postgres_engine, owner, ALL)
    before = state(postgres_engine, *scopes(owner))
    value = create(client, key, owner, {}, {"category_id": str(uuid4()), "amount": "0"})
    assert code(value) == "amount_invalid" and value["error"]["index"] == 1
    assert state(postgres_engine, *scopes(owner)) == before
    # A rule only the ledger checks is reported for that item alone.
    mixed = create(client, key, owner, {}, {"category_id": str(uuid4())})
    assert [item["status"] for item in mixed["results"]] == ["applied", "failed"]
    assert mixed["results"][1]["error"]["code"] == "not_found"
    assert mixed["results"][1]["error"]["message"]


@pytest.mark.parametrize(
    ("changes", "expected"),
    [
        ({"date": "2026-02-30"}, "date.invalid"),
        ({"date": "2026-02-30", "time": "10:00"}, "date_invalid"),
        ({"note": "a\x00b"}, "arguments_invalid"),
        ({"tag_ids": [str(UUID(int=1))] * 2}, "duplicate_tag"),
        ({"amount": "9" * 18}, "amount_invalid"),
        ({"type": "transfer"}, "two_accounts_required"),
    ],
)
def test_unusable_values_are_refused_with_a_reason(client, postgres_engine, changes, expected):
    owner = actor(postgres_engine)
    key, _ = make_key(postgres_engine, owner, ALL)
    before = state(postgres_engine, *scopes(owner))
    value = create(client, key, owner, changes)
    assert code(value) == expected
    assert value["error"]["message"] != explain("unknown")
    assert state(postgres_engine, *scopes(owner)) == before


def test_the_later_editor_gets_a_conflict_with_current_content(client, postgres_engine):
    owner = actor(postgres_engine)
    key, _ = make_key(postgres_engine, owner, ALL)
    identifier = bill(postgres_engine, owner)
    push(
        postgres_engine,
        owner,
        operation(
            owner.book_id,
            "bill",
            expense(owner.book_id, note="用户改的"),
            identifier=identifier,
            action="update",
            revision="1",
        ),
    )
    value = update(client, key, identifier, 1, note="AI 改的")
    assert code(value) == "revision_conflict"
    assert value["error"]["current"]["note"] == "用户改的"
    assert value["error"]["current"]["revision"] == "2"
    assert row(postgres_engine, identifier).payload["note"] == "用户改的"


def test_undo_leaves_what_was_edited_later(client, postgres_engine):
    owner = actor(postgres_engine)
    key, _ = make_key(postgres_engine, owner, ALL)
    made = create(client, key, owner, {"note": "一"}, {"note": "二"})
    kept, removed = (item["id"] for item in made["results"])
    push(
        postgres_engine,
        owner,
        operation(
            owner.book_id,
            "bill",
            expense(owner.book_id, note="用户改的"),
            identifier=kept,
            action="update",
            revision="1",
        ),
    )
    value = app_undo(client, owner, made["change_id"])
    assert not value["undone"]
    assert [item["status"] for item in value["results"]] == ["skipped", "undone"]
    assert value["results"][0]["error"]["code"] == "changed_since"
    assert value["results"][0]["error"]["message"]
    assert not row(postgres_engine, kept).deleted and row(postgres_engine, removed).deleted


def test_transfers_receipts_and_discounts(client, postgres_engine):
    owner = actor(postgres_engine)
    cash = account(postgres_engine, owner)
    card = account(postgres_engine, owner, kind="credit_card", opening="-50000")
    dollars = account(postgres_engine, owner, kind="bank", currency="USD", opening="0")
    key, _ = make_key(postgres_engine, owner, ALL)
    pair = {"type": "transfer", "from_account_id": str(cash), "to_account_id": str(dollars)}

    assert code(create(client, key, owner, {**pair, "amount": "70"})) == "received_amount_required"
    moved = create(
        client,
        key,
        owner,
        {**pair, "amount": "70", "received_amount": "10", "fee": {"amount": "1"}},
        {
            "type": "credit_repayment",
            "from_account_id": str(cash),
            "to_account_id": str(card),
            "amount": "100",
        },
    )
    assert [r["status"] for r in moved["results"]] == ["applied"] * 2
    assert [balance(postgres_engine, a) for a in (cash, dollars, card)] == [82900, 1000, -40000]
    value = update(client, key, moved["results"][0]["id"], 1, amount="140", received_amount="20")
    first(value)
    assert [balance(postgres_engine, a) for a in (cash, dollars)] == [75900, 2000]

    spent = create(
        client,
        key,
        owner,
        {"amount": "80", "original_amount": "100", "account_id": str(cash), "reimbursable": True},
    )
    source = first(spent)
    assert row(postgres_engine, source).payload["discount_minor"] == "2000"
    assert code(update(client, key, source, 1, amount="70")) == "original_amount_required"
    back = create(
        client,
        key,
        owner,
        {
            "type": "refund",
            "amount": "30",
            "account_id": str(cash),
            "source_bills": [{"bill_id": source, "amount": "30"}],
        },
        {
            "type": "reimbursement",
            "amount": "50",
            "account_id": str(cash),
            "source_bills": [{"bill_id": source, "amount": "50"}],
        },
    )
    assert [r["status"] for r in back["results"]] == ["applied"] * 2
    assert balance(postgres_engine, cash) == 75900
    shown = call(client, key, "get_bill", bill_id=back["results"][0]["id"])["bill"]
    assert shown["source_bills"] == [{"bill_id": source, "amount": "30.00", "currency": "CNY"}]
    over = create(
        client,
        key,
        owner,
        {"type": "refund", "amount": "1", "source_bills": [{"bill_id": source, "amount": "1"}]},
    )
    assert over["results"][0]["error"]["code"] == "allocation.exceeds_remaining"
    assert (
        code(create(client, key, owner, {"type": "reimbursement", "amount": "1"}))
        == "allocation_amount_mismatch"
    )

    # Deleted together with its receipts, then all restored and linked again.
    before = state(postgres_engine, *scopes(owner))
    revision = row(postgres_engine, source).revision
    gone = remove(
        client,
        key,
        ("bill", source, revision),
        *(("bill", item["id"], item["revision"]) for item in back["results"]),
    )
    assert [r["status"] for r in gone["results"]] == ["applied"] * 3
    result = app_undo(client, owner, gone["change_id"])
    assert result["undone"], result
    after = state(postgres_engine, *scopes(owner))
    assert balance(postgres_engine, cash) == 75900 and len(after[0]) == len(before[0])
    links = {
        item["source_bill_id"]
        for payload, _ in after[0].values()
        for item in payload.get("allocations", [])
    }
    assert len(links) == 1 and links != {source} and links <= after[0].keys()


def test_foreign_currency_uses_the_given_rate(client, postgres_engine):
    owner = actor(postgres_engine)
    key, _ = make_key(postgres_engine, owner, ALL)
    item = {"amount": "10", "currency": "USD"}
    assert code(create(client, key, owner, item)) == "fx.rate_required"
    identifier = first(create(client, key, owner, {**item, "exchange_rate": "7.1"}))
    assert row(postgres_engine, identifier).payload["reporting"]["report_amount_minor"] == "7100"
    first(update(client, key, identifier, 1, amount="20"))
    assert row(postgres_engine, identifier).payload["reporting"]["report_amount_minor"] == "14200"
    first(update(client, key, identifier, 2, currency="CNY", amount="50"))
    assert row(postgres_engine, identifier).payload["reporting"] is None


def test_without_the_asset_permission_accounts_stay_but_cannot_be_chosen(client, postgres_engine):
    owner = actor(postgres_engine)
    cash = account(postgres_engine, owner)
    identifier = bill(postgres_engine, owner, account_id=cash)
    key, _ = make_key(postgres_engine, owner, ("bills.read", "bills.write", "delete"))
    for changes in ({"account_id": str(cash)}, {"account_id": None}):
        assert code(update(client, key, identifier, 1, **changes)) == "assets_permission_required"
    assert code(create(client, key, owner, {"account_id": str(cash)})) == (
        "assets_permission_required"
    )
    value = update(client, key, identifier, 1, amount="2")
    first(value)
    assert balance(postgres_engine, cash) == 100000 - 200
    assert "合成账户" not in str(value) and str(cash) not in str(value)
    assert undo(client, key, value)["undone"]
    assert balance(postgres_engine, cash) == 100000 - 100
    # The write permission did not open the account itself.
    assert code(call(client, key, "list_accounts")) == "tool_unavailable"


def test_bills_paid_by_another_member_only_change_their_description(client, postgres_engine):
    owner, member = actor(postgres_engine), actor(postgres_engine)
    share(postgres_engine, owner, member)
    cash = account(postgres_engine, owner)
    identifier = bill(postgres_engine, owner, account_id=cash, note="原来")
    key, _ = make_key(postgres_engine, member, ALL)
    assert code(update(client, key, identifier, 1, amount="2")) == "shared_money"
    assert code(remove(client, key, ("bill", identifier, 1))) == "shared_money"
    value = update(client, key, identifier, 1, note="改备注")
    first(value)
    stored = row(postgres_engine, identifier).payload
    assert stored["note"] == "改备注" and stored["account_id"] == str(cash)
    assert undo(client, key, value)["undone"]
    stored = row(postgres_engine, identifier).payload
    assert stored["note"] == "原来" and stored["account_id"] == str(cash)
    assert balance(postgres_engine, cash) == 100000 - 100
    # Nor can the member's key post to the owner's private account.
    assert code(create(client, key, owner, {"account_id": str(cash)})) == "account_unavailable"


def test_categories_tags_and_budgets(client, postgres_engine):
    owner = actor(postgres_engine)
    key, _ = make_key(postgres_engine, owner, ALL)
    base = state(postgres_engine, *scopes(owner))
    book = {"book_id": str(owner.book_id)}

    def save(kind, /, **values):
        return call(client, key, f"save_{kind}", request_id=rid(), **book, **values)

    parent = save("category", name="餐饮", kind="expense")
    child = save("category", name="午餐", kind="expense", parent_id=first(parent), emoji="🍜")
    duplicate = save("category", name=" 餐饮 ", kind="expense")
    assert code(duplicate) == "name_exists"
    assert duplicate["error"]["existing_id"] == first(parent)
    group = save("tag", name="项目", is_group=True)
    label = save("tag", name="甲", group_id=first(group))
    budget = save(
        "budget",
        from_date="2026-12-01",
        to_date="2026-12-31",
        total="1000",
        categories=[{"category_id": first(parent), "limit": "400"}],
    )
    shown = call(client, key, "list_budgets", **book)["budgets"][0]
    assert (shown["from_date"], shown["to_date"]) == ("2026-12-01", "2026-12-31")
    assert shown["total"]["amount"] == "1000.00"
    small = save("budget", id=first(budget), revision="1", total="100")
    assert code(small) == "budget_total_below_categories"
    renamed = save("category", id=first(child), revision="1", name="早餐", archived=True)
    assert row(postgres_engine, first(child)).payload["glyph"] == "🍜"
    assert undo(client, key, renamed)["undone"]
    payload = row(postgres_engine, first(child)).payload
    assert payload["name"] == "午餐" and not payload["archived"] and payload["glyph"] == "🍜"
    # Adding an icon and undoing it removes the icon again.
    icon = save("category", id=first(parent), revision="1", emoji="饭")
    assert undo(client, key, icon)["undone"]
    assert row(postgres_engine, first(parent)).payload.get("glyph") is None

    used = remove(client, key, ("category", first(parent), 3))
    assert used["results"][0]["error"]["code"] == "entity_in_use"
    before = state(postgres_engine, *scopes(owner))
    gone = remove(
        client,
        key,
        ("tag", first(group), 1),
        ("tag", first(label), 1),
        ("category", first(parent), 3),
        ("category", first(child), 3),
        ("budget", first(budget), 1),
    )
    assert [r["status"] for r in gone["results"]] == ["applied"] * 5, gone
    assert state(postgres_engine, *scopes(owner)) == base
    result = undo(client, key, gone)
    assert result["undone"], result
    after = state(postgres_engine, *scopes(owner))[0]
    assert len(after) == len(before[0])
    by_name = {p.get("name"): (i, p) for i, (p, _) in after.items()}
    assert by_name["午餐"][1]["parent_id"] == by_name["餐饮"][0]
    assert by_name["甲"][1]["group_id"] == by_name["项目"][0]


def test_restoring_a_balance_adjustment_keeps_its_original_movement(client, postgres_engine):
    owner = actor(postgres_engine)
    cash = account(postgres_engine, owner)
    identifier = bill(
        postgres_engine,
        owner,
        bill_type="balance_adjustment",
        amount="500",
        account_id=cash,
        target_balance_minor="99500",
    )
    key, _ = make_key(postgres_engine, owner, ALL)
    assert code(update(client, key, identifier, 1, amount="9")) == "adjustment_fixed"
    gone = remove(client, key, ("bill", identifier, 1))
    first(gone)
    bill(postgres_engine, owner, account_id=cash, amount="100")
    assert balance(postgres_engine, cash) == 99900
    assert undo(client, key, gone)["undone"]
    assert balance(postgres_engine, cash) == 99400


ARGUMENTS = {
    "create_bills": lambda ids: {
        "book_id": ids["book"],
        "bills": [{"type": "expense", "amount": "1", "date": "2026-12-01"}],
    },
    "update_bills": lambda ids: {
        "bills": [{"bill_id": ids["bill"], "revision": "1", "note": "改"}]
    },
    "save_category": lambda ids: {"book_id": ids["book"], "name": "新", "kind": "expense"},
    "save_tag": lambda ids: {"book_id": ids["book"], "name": "新"},
    "save_budget": lambda ids: {
        "book_id": ids["book"],
        "from_date": "2026-01-01",
        "to_date": "2026-01-31",
        "total": "1",
    },
    "delete_bill": lambda ids: {"items": [{"type": "bill", "id": ids["bill"], "revision": "1"}]},
    "delete_tag": lambda ids: {"items": [{"type": "tag", "id": ids["tag"], "revision": "1"}]},
}
NEEDED = {
    "create_bills": {"bills.write"},
    "update_bills": {"bills.write"},
    "save_category": {"catalog.write"},
    "save_tag": {"catalog.write"},
    "save_budget": {"catalog.write"},
    "delete_bill": {"bills.write", "delete"},
    "delete_tag": {"catalog.write", "delete"},
}
GRANTS = [
    {"bills.read", *extra}
    for size in range(5)
    for extra in itertools.combinations(DAILY[1:] + ("delete",), size)
    if "delete" not in extra or {"bills.write", "catalog.write"} & set(extra)
]


@pytest.mark.parametrize("role", ["owner", "editor", "viewer", "former", "excluded"])
def test_permission_matrix(client, postgres_engine, fresh_limits, monkeypatch, role):
    """Every grant and role against every write; refusals leave the ledger untouched."""
    monkeypatch.setattr(fresh_limits.requests, "limit", 10**6)
    owner, member = actor(postgres_engine), actor(postgres_engine)
    user = owner if role == "owner" else member
    if role != "owner":
        share(postgres_engine, owner, member, "viewer" if role == "viewer" else "editor")
    keys = {}
    for index, grant in enumerate(GRANTS):
        books = [member.book_id] if role == "excluded" else None
        keys[index], _ = make_key(postgres_engine, user, sorted(grant), books)
    if role == "former":
        revoke(postgres_engine, owner, member)
    for (index, grant), action in itertools.product(enumerate(GRANTS), ARGUMENTS):
        ids = {
            "book": str(owner.book_id),
            "bill": bill(postgres_engine, owner),
            "tag": tag(postgres_engine, owner, uuid4().hex),
        }
        name = "delete_items" if action.startswith("delete_") else action
        arguments = ARGUMENTS[action](ids)
        if "name" in arguments:
            arguments["name"] = uuid4().hex
        before = state(postgres_engine, owner.book_id, owner.principal.user_id)
        value = call(client, keys[index], name, request_id=rid(), **arguments)
        allowed = NEEDED[action] <= grant and role in {"owner", "editor"}
        ok = "results" in value and value["results"][0]["status"] == "applied"
        assert ok == allowed, (role, grant, action, value)
        after = state(postgres_engine, owner.book_id, owner.principal.user_id)
        assert (after != before) == allowed, (role, grant, action)
    listed = set(TOOLS)
    assert set(ARGUMENTS) - {"delete_bill", "delete_tag"} | {"delete_items"} <= listed


def test_changes_belong_to_their_key_and_user(client, postgres_engine):
    owner, stranger = actor(postgres_engine), actor(postgres_engine)
    one, one_id = make_key(postgres_engine, owner, ALL)
    two, _ = make_key(postgres_engine, owner, ALL)
    made = create(client, one, owner, *({"note": f"第 {n}"} for n in range(7)))
    listed = call(client, one, "list_changes")["changes"]
    assert [change["id"] for change in listed] == [made["change_id"]]
    assert listed[0]["item_count"] == 7 and len(listed[0]["items"]) == 5
    assert listed[0]["items"][0]["label"] == {
        "name": "第 0",
        "date": "2026-12-01",
        "type": "expense",
        "amount": "10.00",
        "currency": "CNY",
    }
    assert call(client, two, "list_changes")["changes"] == []
    assert code(undo(client, two, made)) == "not_found"
    headers = {"authorization": f"Bearer {owner.token}"}
    mine = client.get("/api/v1/ai-changes", headers=headers).json()
    assert mine["changes"][0]["key_id"] == str(one_id) and mine["changes"][0]["can_undo"]
    path = f"/api/v1/ai-changes/{made['change_id']}"
    assert len(client.get(path, headers=headers).json()["items"]) == 7
    other = {"authorization": f"Bearer {stranger.token}"}
    assert client.get("/api/v1/ai-changes", headers=other).json()["changes"] == []
    assert client.get(path, headers=other).status_code == 404
    assert client.post(path + "/undo", headers=other).status_code == 404
    # The user can undo after the key has been revoked.
    client.delete(f"/api/v1/ai-keys/{one_id}", headers=headers)
    assert app_undo(client, owner, made["change_id"])["undone"]
    assert client.get(path, headers=headers).json()["undone_count"] == 7


def test_a_key_may_take_back_its_own_new_bill_without_delete(client, postgres_engine):
    owner = actor(postgres_engine)
    key, _ = make_key(postgres_engine, owner, DAILY)
    made = create(client, key, owner, {})
    assert undo(client, key, made)["undone"]
    assert row(postgres_engine, first(made)).deleted


def test_undo_expires_and_old_content_is_erased(client, postgres_engine):
    owner = actor(postgres_engine)
    key, _ = make_key(postgres_engine, owner, ALL)
    identifier = bill(postgres_engine, owner, note="私密内容")
    value = update(client, key, identifier, 1, note="新")
    change_id = UUID(value["change_id"])

    def age(days):
        with Session(postgres_engine) as session:
            session.get(AiChange, change_id).created_at = now() - timedelta(days=days)
            session.commit()
            writing.purge(session)
            session.commit()

    def before():
        with Session(postgres_engine) as session:
            return session.get(AiChangeItem, (change_id, 0)).before

    age(6)
    assert before()["payload"]["note"] == "私密内容"
    age(7)
    assert before() is None
    assert code(undo(client, key, value)) == "undo_expired"
    assert not call(client, key, "list_changes")["changes"][0]["can_undo"]
    age(90)
    assert call(client, key, "list_changes")["changes"] == []
    with Session(postgres_engine) as session:
        assert session.get(AiChange, change_id) is None


def test_a_key_unused_for_months_can_still_write(client, postgres_engine):
    owner = actor(postgres_engine)
    key, _ = make_key(postgres_engine, owner, ALL)
    create(client, key, owner, {})
    bill(postgres_engine, owner)
    with Session(postgres_engine) as session:
        for item in session.scalars(select(SyncClient)):
            if item.user_id == owner.principal.user_id:
                item.valid_until = now() - timedelta(days=1)
        session.commit()
    first(create(client, key, owner, {}))
    # An app with an outdated copy is still told to synchronize first.
    assert (
        push(postgres_engine, owner, operation(owner.book_id, "bill", expense(owner.book_id)))[0][
            "error"
        ]["code"]
        == "resync_required"
    )


def test_worker_erases_old_content_while_idle(postgres_engine, monkeypatch, tmp_path):
    from flowtrace_server.config import Settings
    from flowtrace_server.worker import runtime

    calls = []
    monkeypatch.setattr(runtime, "purge", lambda session: calls.append(1))
    worker = runtime.Worker(
        postgres_engine, Settings(_env_file=None, database_url=None, data_directory=tmp_path)
    )
    try:
        assert worker.run_once() is False and worker.run_once() is False
    finally:
        worker.close()
    assert calls == [1]
