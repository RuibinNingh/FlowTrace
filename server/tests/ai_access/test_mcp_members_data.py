"""AI management of members, imports and exports."""

from uuid import UUID, uuid4

import pytest
from ai_helpers import bill, call, category, code, make_key, tag
from sqlalchemy import func, select
from sqlalchemy.orm import Session
from sync.helpers import account, actor, share

from flowtrace_server.ai_access import transfers
from flowtrace_server.ai_access.permissions import ALL_PERMISSIONS
from flowtrace_server.books.models import BookInvite, BookMembership
from flowtrace_server.imports.models import ImportBatch
from flowtrace_server.sync.models import SyncEntity

pytestmark = pytest.mark.postgres
DAY = "2026-12-01"


@pytest.fixture
def world(client, postgres_engine):
    owner = actor(postgres_engine)
    key, _ = make_key(postgres_engine, owner, ALL_PERMISSIONS)

    def use(name, /, **arguments):
        values = {"request_id": str(uuid4()), "book_id": str(owner.book_id), **arguments}
        return call(client, key, name, **values)

    return owner, key, use


def bearer(who):
    return {"authorization": f"Bearer {who.token}"}


def count(engine, book_id):
    with Session(engine) as session:
        return session.scalar(
            select(func.count())
            .select_from(SyncEntity)
            .where(
                SyncEntity.scope_id == book_id,
                SyncEntity.entity_type == "bill",
                SyncEntity.deleted.is_(False),
            )
        )


def role(engine, owner, member):
    with Session(engine) as session:
        row = session.get(BookMembership, (owner.book_id, member.principal.user_id))
        return row.role if row and row.active else None


def entry(client, key, change_id):
    changes = call(client, key, "list_changes")["changes"]
    return next(item for item in changes if item["id"] == change_id)


def item(source_id, **values):
    return {"source_id": source_id, "type": "expense", "amount": "12.5", "date": DAY, **values}


def statuses(value):
    assert "results" in value, value
    return [row["status"] for row in value["results"]]


def test_an_invited_person_joins_is_changed_and_removed(client, postgres_engine, world):
    owner, key, use = world
    guest, approver = actor(postgres_engine), actor(postgres_engine)
    request = str(uuid4())
    invited = use("invite_member", request_id=request, role="editor", days=3)
    assert statuses(invited) == ["applied"] and invited["invite_code"]
    again = use("invite_member", request_id=request, role="editor", days=3)
    assert again["results"][0]["repeated"] and "invite_code" not in again
    with Session(postgres_engine) as session:
        invites = select(BookInvite).where(BookInvite.book_id == owner.book_id)
        assert len(list(session.scalars(invites))) == 1
    joined = client.post(
        "/api/v1/books/join", json={"token": invited["invite_code"]}, headers=bearer(guest)
    )
    assert joined.status_code == 200 and role(postgres_engine, owner, guest) == "editor"
    assert (
        code(use("remove_member", user_id=str(guest.principal.user_id)))
        == "book_removal_impossible"
    )
    share(postgres_engine, owner, approver, "viewer")
    who = {"user_id": str(approver.principal.user_id)}
    assert {m["role"] for m in use_read(client, key, owner)} == {"owner", "editor", "viewer"}
    changed = use("change_member_role", **who, role="editor")
    assert statuses(changed) == ["applied"] and role(postgres_engine, owner, approver) == "editor"
    removed = use("remove_member", user_id=str(guest.principal.user_id))
    assert statuses(removed) == ["applied"] and removed["waiting"]
    assert role(postgres_engine, owner, guest) == "editor"
    response = client.post(
        f"/api/v1/books/{owner.book_id}/requests/{removed['request_id']}/answer",
        json={"approve": True},
        headers=bearer(approver),
    )
    assert response.status_code == 204, response.text
    assert role(postgres_engine, owner, guest) is None
    assert code(use("remove_member", user_id=str(guest.principal.user_id))) == "member_not_found"

    for change, kind in ((invited, "invite"), (changed, "member"), (removed, "member")):
        logged = entry(client, key, change["change_id"])
        assert logged["can_undo"] is False and logged["items"][0]["type"] == kind
        refused = call(client, key, "undo_change", change_id=change["change_id"])
        assert code(refused) == "undo_not_supported"
    assert invited["invite_code"] not in str(call(client, key, "list_changes"))


def use_read(client, key, owner):
    return call(client, key, "list_members", book_id=str(owner.book_id))["members"]


def test_an_import_is_checked_saved_once_and_undone_whole(client, postgres_engine, world):
    owner, key, use = world
    food = category(postgres_engine, owner, "餐饮")
    lunch = category(postgres_engine, owner, "午餐", food)
    trip = tag(postgres_engine, owner, "出差")
    cash = account(postgres_engine, owner)
    bills = [
        item("a-1", category="餐饮/午餐", tags=["出差"], account_id=str(cash), note="两行\n备注"),
        item("a-2", category="午餐"),
        item("a-3", type="income"),
    ]
    seen = use("import_bills", source="支付宝", preview=True, bills=bills)
    assert statuses(seen) == ["ready"] * 3 and seen["change_id"] is None
    assert count(postgres_engine, owner.book_id) == 0

    request = "导入 支付宝 十二月"  # Clients make up readable identifiers.
    made = use("import_bills", request_id=request, source="支付宝", bills=bills)
    assert statuses(made) == ["applied"] * 3
    with Session(postgres_engine) as session:
        first = session.get(SyncEntity, UUID(made["results"][0]["id"])).payload
        assert (first["category_id"], first["tag_ids"]) == (lunch, [trip])
        assert first["source"] == "import" and first["note"] == "两行\n备注"
        assert session.get(SyncEntity, cash).balance_minor == 100000 - 1250
    again = use("import_bills", request_id=request, source="支付宝", bills=bills)
    assert [r["id"] for r in again["results"]] == [r["id"] for r in made["results"]]
    assert again["change_id"] == made["change_id"]

    # An overlapping file adds only what is new, also when an old bill was edited since.
    edited = made["results"][1]["id"]
    changed = call(
        client,
        key,
        "update_bills",
        request_id=str(uuid4()),
        bills=[{"bill_id": edited, "revision": "1", "note": "改"}],
    )
    assert statuses(changed) == ["applied"], changed
    more = use("import_bills", source="支付宝", bills=[*bills, item("a-4")])
    assert statuses(more) == ["already_imported"] * 3 + ["applied"]
    assert more["results"][1]["changed_since"]
    assert count(postgres_engine, owner.book_id) == 4
    nothing = use("import_bills", source="支付宝", bills=bills)
    assert statuses(nothing) == ["already_imported"] * 3 and nothing["change_id"] is None

    logged = entry(client, key, made["change_id"])["items"][0]
    assert logged["type"] == "import"
    assert logged["label"] | {"name": "支付宝", "count": 3} == logged["label"]
    blocked = call(client, key, "undo_change", change_id=made["change_id"])
    assert not blocked["undone"]
    assert blocked["results"][0]["error"]["code"] == "import_undo_conflict"
    assert count(postgres_engine, owner.book_id) == 4
    # The user undoes the later import from the app.
    response = client.post(f"/api/v1/ai-changes/{more['change_id']}/undo", headers=bearer(owner))
    assert response.status_code == 200 and response.json()["undone"], response.text
    assert count(postgres_engine, owner.book_id) == 3
    assert statuses(use("import_bills", source="支付宝", bills=[item("a-4")])) == ["applied"]


def test_one_wrong_bill_stops_the_whole_import(client, postgres_engine, world):
    owner, _, use = world
    for name in ("甲", "乙"):
        category(postgres_engine, owner, "其他", category(postgres_engine, owner, name))
    good = item("1")
    wrong = [
        (item("2", category="没有"), "category_missing"),
        (item("2", category="其他"), "category_ambiguous"),
        (item("2", tags=["没有"]), "tag_missing"),
        (item("2", account_id=str(uuid4())), "account_unavailable"),
        (item("2", category_id=str(uuid4())), None),
        (item("2", amount="0"), "amount_invalid"),
    ]
    for bad, expected in wrong:
        value = use("import_bills", source="微信", bills=[good, bad])
        assert value["error"]["index"] == 1, value
        assert expected in {None, code(value)} and value["error"]["message"] != "操作没有完成。"
    assert code(use("import_bills", source="微信", bills=[good, good])) == "duplicate_items"
    assert count(postgres_engine, owner.book_id) == 0
    with Session(postgres_engine) as session:
        batches = select(ImportBatch).where(ImportBatch.user_id == owner.principal.user_id)
        assert session.scalar(batches) is None

    assert statuses(use("import_bills", source="微信", bills=[good])) == ["applied"]
    other = use("import_bills", source="微信", bills=[item("1", amount="99")])
    assert code(other) == "import_source_conflict" and other["error"]["index"] == 0
    similar = use("import_bills", source="银行", preview=True, bills=[good])
    assert similar["results"][0]["possible_duplicate"]


def test_an_import_undone_in_the_app_counts_as_undone(client, postgres_engine, world):
    owner, key, use = world
    made = use("import_bills", source="银行", bills=[item("x")])
    with Session(postgres_engine) as session:
        batch = session.scalar(
            select(ImportBatch).where(ImportBatch.user_id == owner.principal.user_id)
        )
        body = {"client_id": str(owner.principal.client_id), "sync_epoch": str(batch.sync_epoch)}
    url = f"/api/v1/data-tools/imports/{batch.id}/undo"
    response = client.post(url, json=body, headers=bearer(owner))
    assert response.status_code == 200, response.text
    assert call(client, key, "undo_change", change_id=made["change_id"])["undone"]
    assert entry(client, key, made["change_id"])["undone_count"] == 1


def test_an_import_without_the_assets_permission_names_no_account(client, postgres_engine):
    owner = actor(postgres_engine)
    cash = account(postgres_engine, owner)
    key, _ = make_key(postgres_engine, owner, ("bills.read", "data.transfer"))
    value = call(
        client,
        key,
        "import_bills",
        request_id=str(uuid4()),
        book_id=str(owner.book_id),
        source="银行",
        bills=[item("1", account_id=str(cash))],
    )
    assert code(value) == "assets_permission_required"


def test_export_pages_cover_every_bill_once_and_are_logged(
    client, postgres_engine, world, monkeypatch
):
    owner, key, use = world
    monkeypatch.setattr(transfers, "EXPORT_PAGE", 2)
    cash = account(postgres_engine, owner)
    food = category(postgres_engine, owner, "餐饮")
    made = [
        bill(
            postgres_engine,
            owner,
            account_id=str(cash),
            category_id=food,
            business_date=f"2026-10-0{day}",
            note=f"=1+{day}",
        )
        for day in (3, 1, 2, 5)
    ]
    book = {"book_id": str(owner.book_id)}
    first = call(client, key, "export_bills", **book, to_date="2026-10-04")
    second = call(
        client, key, "export_bills", **book, to_date="2026-10-04", offset=first["next_offset"]
    )
    assert second["next_offset"] is None
    rows = [dict(zip(first["columns"], row, strict=True)) for row in first["rows"] + second["rows"]]
    assert [row["id"] for row in rows] == [made[1], made[2], made[0]]
    assert (
        rows[0]
        | {
            "date": "2026-10-01",
            "amount": "1.00",
            "currency": "CNY",
            "category": "餐饮",
            "note": "=1+1",
            "accounts": ["合成账户"],
        }
        == rows[0]
    )
    changes = call(client, key, "list_changes")["changes"]
    assert [change["items"][0]["label"]["count"] for change in changes] == [1, 2]
    assert not any(change["can_undo"] for change in changes)

    blind, _ = make_key(postgres_engine, owner, ("bills.read", "data.transfer"))
    hidden = call(client, blind, "export_bills", **book)
    assert "合成账户" not in str(hidden) and str(cash) not in str(hidden)


def test_a_member_never_learns_the_name_of_anothers_account(client, postgres_engine):
    owner, reader = actor(postgres_engine), actor(postgres_engine)
    share(postgres_engine, owner, reader, "viewer")
    cash = account(postgres_engine, owner)
    bill(postgres_engine, owner, account_id=str(cash))
    key, _ = make_key(postgres_engine, reader, ALL_PERMISSIONS)
    value = call(client, key, "export_bills", book_id=str(owner.book_id))
    assert len(value["rows"]) == 1
    assert "合成账户" not in str(value) and str(cash) not in str(value)
