"""AI management of accounts, balances, rates and books, and undoing it."""

from uuid import UUID, uuid4

import pytest
from ai_helpers import applied, bill, call, category, code, make_key, tag
from sqlalchemy import select
from sqlalchemy.orm import Session
from sync.helpers import account, actor, share

from flowtrace_server.ai_access.permissions import AVAILABLE_PERMISSIONS
from flowtrace_server.attachments.models import AttachmentRef
from flowtrace_server.currencies.models import ValuationRate
from flowtrace_server.sync.models import SyncEntity

pytestmark = pytest.mark.postgres


@pytest.fixture
def world(client, postgres_engine):
    owner = actor(postgres_engine)
    key, _ = make_key(postgres_engine, owner, AVAILABLE_PERMISSIONS)

    def use(name, /, **arguments):
        return call(client, key, name, request_id=str(uuid4()), **arguments)

    return owner, key, use


def row(engine, identifier):
    with Session(engine) as session:
        return session.get(SyncEntity, UUID(str(identifier)))


def done(value):
    assert value["results"][0]["status"] == "applied", value
    return value["results"][0]["id"]


def undo(client, key, value):
    result = call(client, key, "undo_change", change_id=value["change_id"])
    return result["undone"], result


def new_book(use, name="旅行", **values):
    return done(use("create_book", name=name, **values))


def test_accounts_are_created_changed_deleted_and_restored(client, postgres_engine, world):
    owner, key, use = world
    made = use(
        "save_account",
        name=" 招行信用卡 ",
        kind="credit_card",
        opening_balance="-1200.5",
        opening_date="2026-01-01",
        credit={"limit": "20000", "statement_day": 5, "due_days": 20},
    )
    card = done(made)
    stored = row(postgres_engine, card)
    assert stored.scope_id == owner.principal.user_id and stored.balance_minor == -120050
    assert stored.payload["name"] == "招行信用卡"
    assert stored.payload["credit"]["due_mode"] == "days_after"
    shown = next(a for a in call(client, key, "list_accounts")["accounts"] if a["id"] == card)
    assert shown["credit"]["limit"] == {"amount": "20000.00", "currency": "CNY"}

    changed = use("save_account", id=card, revision="1", name="旧卡", opening_balance="0")
    done(changed)
    assert row(postgres_engine, card).balance_minor == 0
    assert row(postgres_engine, card).payload["credit"]["statement_day"] == 5
    assert undo(client, key, changed)[0]
    assert row(postgres_engine, card).balance_minor == -120050

    revision = str(row(postgres_engine, card).revision)
    gone = use("delete_items", items=[{"type": "account", "id": card, "revision": revision}])
    done(gone)
    assert undo(client, key, gone)[0]
    names = {a["name"]: a for a in call(client, key, "list_accounts")["accounts"]}
    assert names["招行信用卡"]["balance"]["amount"] == "-1200.50"
    assert code(use("save_account", name="x", kind="cash", credit={"statement_day": 1})) == (
        "credit_card_required"
    )
    assert code(use("save_account", name="x")) == "name_and_account_kind_required"


def test_balance_adjustment_and_its_undo(client, postgres_engine, world):
    owner, key, use = world
    cash = account(postgres_engine, owner)
    book = {"book_id": str(owner.book_id), "account_id": str(cash)}
    adjusted = use("adjust_balance", **book, balance="800", note="盘点")
    done(adjusted)
    assert row(postgres_engine, cash).balance_minor == 80000
    assert code(use("adjust_balance", **book, balance="800.00")) == "balance_unchanged"
    bill(postgres_engine, owner, account_id=cash, amount="100")
    # The movement is taken back, not the old balance put over later bills.
    assert undo(client, key, adjusted)[0]
    assert row(postgres_engine, cash).balance_minor == 100000 - 100

    dollars = account(postgres_engine, owner, currency="USD", opening="0")
    book["account_id"] = str(dollars)
    assert code(use("adjust_balance", **book, balance="-5")) == "fx.rate_required"
    done(use("adjust_balance", **book, balance="-5", exchange_rate="7.1"))
    assert row(postgres_engine, dollars).balance_minor == -500


def test_bills_and_their_account_can_go_together(client, postgres_engine, world):
    owner, key, use = world
    cash = account(postgres_engine, owner)
    bills = [bill(postgres_engine, owner, account_id=cash) for _ in range(2)]
    items = [{"type": "account", "id": str(cash), "revision": "3"}]
    items += [{"type": "bill", "id": value, "revision": "1"} for value in bills]
    gone = use("delete_items", items=items)
    assert [item["status"] for item in gone["results"]] == ["applied"] * 3, gone
    ok, result = undo(client, key, gone)
    assert ok, result
    accounts = call(client, key, "list_accounts")["accounts"]
    assert [a["balance"]["amount"] for a in accounts] == ["998.00"]


def test_rates_replace_and_return(client, postgres_engine, world):
    owner, key, use = world

    def current():
        found = call(client, key, "list_rates")["rates"]
        return [(item["date"], item["rate"]) for item in found]

    pair = {"from_currency": "USD", "to_currency": "CNY", "date": "2026-12-01"}
    first = use("save_rate", **pair, rate="7.1")
    second = use("save_rate", **pair, rate="7.2")
    assert current() == [("2026-12-01", "7.2")]
    # The first is no longer in effect, so undoing it must not touch the second.
    ok, result = undo(client, key, first)
    assert not ok and result["results"][0]["error"]["code"] == "changed_since"
    assert undo(client, key, second)[0] and current() == [("2026-12-01", "7.1")]
    assert undo(client, key, second)[0] and current() == [("2026-12-01", "7.1")]
    assert undo(client, key, first)[0] and current() == []
    request = {"request_id": str(uuid4()), **pair, "rate": "7.3"}
    one, two = (call(client, key, "save_rate", **request) for _ in range(2))
    assert done(one) == done(two) and two["results"][0]["repeated"]
    with Session(postgres_engine) as session:
        rows = list(
            session.scalars(
                select(ValuationRate).where(ValuationRate.user_id == owner.principal.user_id)
            )
        )
        assert len(rows) == 3 and sum(not item.deleted for item in rows) == 1
    assert code(use("save_rate", **{**pair, "to_currency": "USD"}, rate="1")) == "rate_invalid"
    logged = call(client, key, "list_changes")["changes"][0]["items"][0]
    assert logged["label"]["name"] == "1 USD = 7.3 CNY" and logged["book_id"] is None


def test_books_are_created_changed_and_deleted_when_empty(client, postgres_engine, world):
    owner, key, use = world
    made = use("create_book", name="旅行", currency="JPY", timezone="Asia/Tokyo")
    book = done(made)
    found = {item["id"]: item for item in call(client, key, "list_books")["books"]}[book]
    assert (found["currency"], found["role"], found["revision"]) == ("JPY", "owner", "1")
    changed = use("update_book", book_id=book, revision="1", name="日本", month_start_day=5)
    done(changed)
    # The ordinary book list, used by the app, follows.
    headers = {"authorization": f"Bearer {owner.token}"}
    listed = client.get("/api/v1/books", headers=headers).json()["items"]
    assert ("日本", 5) in [(item["name"], item["month_start_day"]) for item in listed]
    assert undo(client, key, changed)[0]
    assert row(postgres_engine, book).payload["name"] == "旅行"

    label = done(use("save_tag", book_id=book, name="东京"))
    revision = str(row(postgres_engine, book).revision)
    full = use("delete_empty_book", book_id=book, revision=revision)
    assert full["results"][0]["error"]["code"] == "book_not_empty"
    no_tag = use("delete_items", items=[{"type": "tag", "id": label, "revision": "1"}])
    gone = use("delete_empty_book", book_id=book, revision=revision)
    done(gone)
    assert book not in {item["id"] for item in call(client, key, "list_books")["books"]}
    assert undo(client, key, gone)[0]
    names = {item["name"]: item for item in call(client, key, "list_books")["books"]}
    assert names["旅行"]["currency"] == "JPY" and names["旅行"]["id"] != book
    # What was deleted from the old book returns to the restored one.
    assert undo(client, key, no_tag)[0]
    catalog = call(client, key, "list_catalog", book_id=names["旅行"]["id"])
    assert [item["name"] for item in catalog["tags"]] == ["东京"]
    assert code(use("create_book", name="x", currency="ZZZ")) == "currency_unsupported"
    assert code(use("create_book", name="x", timezone="Mars/Base")) == "date.invalid_timezone"


def test_moving_bills_matches_names_and_can_be_undone(client, postgres_engine, world):
    owner, key, use = world
    cash = account(postgres_engine, owner)
    food = category(postgres_engine, owner, "餐饮")
    lunch = category(postgres_engine, owner, "午餐", food)
    trip = tag(postgres_engine, owner, "出差")
    moved = bill(
        postgres_engine, owner, account_id=cash, category_id=lunch, tag_ids=[trip], note="午饭"
    )
    target = new_book(use)

    def move(**extra):
        revision = str(row(postgres_engine, moved).revision)
        return use(
            "move_bills",
            target_book_id=target,
            bills=[{"bill_id": moved, "revision": revision, **extra}],
        )

    missing = move()
    assert code(missing) == "move_category_missing" and missing["error"]["names"] == ["午餐"]
    # A category of the same name at another level is not the same category.
    done(use("save_category", book_id=target, name="午餐", kind="expense"))
    assert code(move()) == "move_category_missing"
    parent = done(use("save_category", book_id=target, name="餐饮", kind="expense"))
    child = done(
        use("save_category", book_id=target, name="午餐", kind="expense", parent_id=parent)
    )
    assert code(move()) == "move_tag_missing"
    label = done(use("save_tag", book_id=target, name="出差"))
    value = move()
    assert done(value) == moved
    stored = row(postgres_engine, moved)
    assert str(stored.scope_id) == target and stored.payload["category_id"] == child
    assert stored.payload["tag_ids"] == [label] and stored.payload["account_id"] == str(cash)
    assert row(postgres_engine, cash).balance_minor == 100000 - 100
    ok, result = undo(client, key, value)
    assert ok, result
    stored = row(postgres_engine, moved)
    assert stored.scope_id == owner.book_id and stored.payload["category_id"] == lunch
    assert stored.payload["tag_ids"] == [trip]
    done(move(category_id=None, tag_ids=[]))
    assert row(postgres_engine, moved).payload["category_id"] is None

    foreign = new_book(use, "日本", currency="JPY")
    other = bill(postgres_engine, owner)
    item = [{"bill_id": other, "revision": "1"}]
    assert code(use("move_bills", target_book_id=foreign, bills=item)) == "move_currency_mismatch"
    same = use("move_bills", target_book_id=str(owner.book_id), bills=item)
    assert code(same) == "move_same_book"
    with Session(postgres_engine) as session:
        assert session.scalar(select(AttachmentRef).limit(1)) is None


def test_a_key_for_chosen_books_stays_inside_them(client, postgres_engine):
    owner, other = actor(postgres_engine), actor(postgres_engine)
    share(postgres_engine, other, owner)
    key, _ = make_key(postgres_engine, owner, AVAILABLE_PERMISSIONS, books=[owner.book_id])
    values = {"request_id": str(uuid4())}
    assert code(call(client, key, "create_book", name="x", **values)) == "all_books_required"
    moved = bill(postgres_engine, owner)
    value = call(
        client,
        key,
        "move_bills",
        target_book_id=str(other.book_id),
        bills=[{"bill_id": moved, "revision": "1"}],
        **values,
    )
    assert code(value) == "scope_forbidden"
    assert row(postgres_engine, moved).scope_id == owner.book_id
    applied(postgres_engine, owner, "tag", {"name": "仍可用", "color": "#2279D7"})
