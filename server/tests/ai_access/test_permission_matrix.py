"""Every tool against every permission and every relation to the book.

A tool must work with exactly the permissions it declares here, and must refuse
when any single one is missing even though the key holds all the others.
"""

from dataclasses import dataclass, field
from uuid import UUID, uuid4

import pytest
from ai_helpers import applied, bill, call, make_key, tag, tools
from sqlalchemy import delete, select
from sqlalchemy.orm import Session
from sync.helpers import account, actor, revoke, share

from flowtrace_server.ai_access.models import AiKey
from flowtrace_server.ai_access.permissions import ALL_PERMISSIONS
from flowtrace_server.ai_access.tools import TOOLS
from flowtrace_server.auth.dependencies import WRITE_PERMISSIONS, KeyGrant
from flowtrace_server.books.models import BookInvite, BookMembership
from flowtrace_server.currencies.models import ValuationRate
from flowtrace_server.people.models import BookRequest
from flowtrace_server.sync.models import LedgerEntry, SyncEntity

pytestmark = pytest.mark.postgres
READ, ASSETS, BILLS, CATALOG, DELETE, ACCOUNTS, BOOKS, MEMBERS, DATA, FAVORS = ALL_PERMISSIONS
ROLES = ("owner", "editor", "viewer", "former", "excluded")
OWNER, EDIT, VIEW = {"owner"}, {"owner", "editor"}, {"owner", "editor", "viewer"}
ANY = set(ROLES)  # Concerns only what belongs to the user.
DAY = "2026-12-01"


@dataclass(frozen=True)
class Case:
    tool: str
    needed: set
    roles: set
    arguments: object = field(default=lambda w: {})
    writes: bool = True


def reads(tool, needed, roles, arguments=lambda w: {}):
    return Case(tool, needed, roles, arguments, writes=False)


CASES = [
    reads("list_books", {READ}, ANY),
    reads("list_favors", {FAVORS}, ANY),
    reads("list_catalog", {READ}, VIEW, lambda w: {"book_id": w["book"]}),
    reads("search_bills", {READ}, VIEW, lambda w: {"book_ids": [w["book"]]}),
    reads("get_bill", {READ}, VIEW, lambda w: {"bill_id": w["bill"]}),
    reads(
        "get_report",
        {READ},
        VIEW,
        lambda w: {"book_id": w["book"], "from_date": DAY, "to_date": DAY},
    ),
    reads("list_budgets", {READ}, VIEW, lambda w: {"book_id": w["book"]}),
    reads("list_accounts", {ASSETS}, ANY),
    reads("list_rates", {ASSETS}, ANY),
    reads("get_asset_overview", {ASSETS}, ANY),
    reads("get_asset_overview", {ASSETS}, VIEW, lambda w: {"book_id": w["book"]}),
    reads("get_asset_history", {ASSETS}, ANY, lambda w: {"from_date": DAY, "to_date": DAY}),
    Case(
        "create_bills",
        {BILLS},
        EDIT,
        lambda w: {
            "book_id": w["book"],
            "bills": [{"type": "expense", "amount": "1", "date": DAY}],
        },
    ),
    Case(
        "update_bills",
        {BILLS},
        EDIT,
        lambda w: {"bills": [{"bill_id": w["bill"], "revision": "1", "note": "改"}]},
    ),
    Case(
        "save_category",
        {CATALOG},
        EDIT,
        lambda w: {"book_id": w["book"], "name": "新", "kind": "expense"},
    ),
    Case("save_tag", {CATALOG}, EDIT, lambda w: {"book_id": w["book"], "name": "新"}),
    Case(
        "save_budget",
        {CATALOG},
        EDIT,
        lambda w: {"book_id": w["book"], "from_date": DAY, "to_date": DAY, "total": "1"},
    ),
    Case(
        "delete_items",
        {BILLS, DELETE},
        EDIT,
        lambda w: {"items": [{"type": "bill", "id": w["bill"], "revision": "1"}]},
    ),
    Case(
        "delete_items",
        {CATALOG, DELETE},
        EDIT,
        lambda w: {"items": [{"type": "tag", "id": w["tag"], "revision": "1"}]},
    ),
    Case(
        "delete_items",
        {ASSETS, ACCOUNTS, DELETE},
        ANY,
        lambda w: {"items": [{"type": "account", "id": w["account"], "revision": "1"}]},
    ),
    Case("save_account", {ACCOUNTS}, ANY, lambda w: {"name": "新", "kind": "cash"}),
    Case(
        "save_account",
        {ASSETS, ACCOUNTS},
        ANY,
        lambda w: {"id": w["account"], "revision": "1", "name": "改"},
    ),
    Case(
        "adjust_balance",
        {ASSETS, ACCOUNTS},
        EDIT,
        lambda w: {"book_id": w["book"], "account_id": w["account"], "balance": "5"},
    ),
    Case(
        "save_rate",
        {ACCOUNTS},
        ANY,
        lambda w: {"from_currency": "USD", "to_currency": "CNY", "date": DAY, "rate": "7"},
    ),
    Case("create_book", {BOOKS}, ANY - {"excluded"}, lambda w: {"name": "新账本"}),
    Case(
        "update_book",
        {BOOKS},
        EDIT,
        lambda w: {"book_id": w["book"], "revision": w["book_revision"], "name": "改名"},
    ),
    Case(
        "delete_empty_book",
        {BOOKS},
        OWNER,
        lambda w: {"book_id": w["empty"], "revision": w["empty_revision"]},
    ),
    reads("list_members", {MEMBERS}, VIEW, lambda w: {"book_id": w["book"]}),
    Case("invite_member", {MEMBERS}, EDIT, lambda w: {"book_id": w["book"]}),
    Case(
        "change_member_role",
        {MEMBERS},
        EDIT,
        lambda w: {"book_id": w["book"], "user_id": w["member"], "role": "editor"},
    ),
    Case(
        "remove_member",
        {MEMBERS},
        EDIT,
        lambda w: {"book_id": w["book"], "user_id": w["member"]},
    ),
    Case(
        "import_bills",
        {DATA},
        EDIT,
        lambda w: {
            "book_id": w["book"],
            "source": "合成",
            "bills": [{"source_id": w["bill"], "type": "expense", "amount": "1", "date": DAY}],
        },
    ),
    reads("export_bills", {DATA}, VIEW, lambda w: {"book_id": w["book"]}),
    Case(
        "move_bills",
        {BOOKS},
        EDIT,
        lambda w: {
            "target_book_id": w["own_book"],
            "bills": [{"bill_id": w["bill"], "revision": "1"}],
        },
    ),
]
# Available with any one write permission; what they reach is tested with the log.
SHARED_BY_WRITERS = {"list_changes", "undo_change"}


def everything(engine, *users):
    """All content of the given users' books and private scopes."""
    with Session(engine) as session:
        mine = select(BookMembership.book_id).where(BookMembership.user_id.in_(users))
        rows = list(session.scalars(select(BookMembership).where(BookMembership.book_id.in_(mine))))
        scopes = {row.book_id for row in rows} | set(users)
        return (
            sorted(
                (str(row.id), str(row.scope_id), row.deleted, str(row.payload), row.balance_minor)
                for row in session.scalars(
                    select(SyncEntity).where(SyncEntity.scope_id.in_(scopes))
                )
            ),
            sorted(
                (str(row.bill_id), str(row.account_id), row.amount_minor)
                for row in session.scalars(
                    select(LedgerEntry).where(LedgerEntry.book_id.in_(scopes))
                )
            ),
            sorted((str(row.book_id), str(row.user_id), row.role, row.active) for row in rows),
            sorted(
                (str(row.id), row.deleted)
                for row in session.scalars(
                    select(ValuationRate).where(ValuationRate.user_id.in_(users))
                )
            ),
            sorted(
                str(row.id)
                for row in session.scalars(select(BookInvite).where(BookInvite.book_id.in_(scopes)))
            ),
            sorted(
                (str(row.id), row.state)
                for row in session.scalars(
                    select(BookRequest).where(BookRequest.book_id.in_(scopes))
                )
            ),
        )


def new_book(engine, owner):
    values = {"name": "空", "currency": "CNY", "timezone": "Asia/Shanghai", "month_start_day": 1}
    return applied(engine, owner, "book", values, scope=owner.principal.user_id)


def revision(engine, identifier):
    with Session(engine) as session:
        return str(session.get(SyncEntity, UUID(str(identifier))).revision)


def test_every_tool_has_a_case():
    assert {case.tool for case in CASES} | SHARED_BY_WRITERS == set(TOOLS)
    assert all(TOOLS[case.tool].read_only != case.writes for case in CASES)


@pytest.mark.parametrize("entity_type", sorted(set(WRITE_PERMISSIONS) - {"book"}))
def test_the_writer_itself_asks_for_the_delete_permission(entity_type):
    """The delete tool already asks; this second check covers any other way in."""
    permission = WRITE_PERMISSIONS[entity_type]
    alone, both = (KeyGrant(frozenset(p), None) for p in ({permission}, {permission, DELETE}))
    assert alone.may_write(entity_type, "update") and both.may_write(entity_type, "delete")
    assert not alone.may_write(entity_type, "delete")


def test_the_list_offers_exactly_the_usable_tools(client, postgres_engine):
    owner = actor(postgres_engine)
    key, record = make_key(postgres_engine, owner)
    for permission in ALL_PERMISSIONS:
        grant(postgres_engine, record, {permission})
        expected = {name for name, tool in TOOLS.items() if permission in needs(tool)}
        assert set(tools(client, key)) == expected


def needs(tool):
    return {tool.permission} if isinstance(tool.permission, str) else tool.permission


def grant(engine, record_id, permissions, books=None):
    """Set any combination, including those the key form would refuse."""
    with Session(engine) as session:
        key = session.get(AiKey, record_id)
        key.permissions = sorted(permissions)
        key.all_books, key.book_ids = books is None, [str(value) for value in books or []]
        session.commit()


@pytest.mark.parametrize("role", ROLES)
def test_matrix(client, postgres_engine, fresh_limits, monkeypatch, role):
    monkeypatch.setattr(fresh_limits.requests, "limit", 10**6)
    owner = actor(postgres_engine)
    user = owner if role == "owner" else actor(postgres_engine)
    if role != "owner":
        share(postgres_engine, owner, user, "viewer" if role == "viewer" else "editor")
    key, record = make_key(postgres_engine, user)
    own_book = new_book(postgres_engine, user)
    if role == "former":
        revoke(postgres_engine, owner, user)
    books = [own_book] if role == "excluded" else None
    users = {owner.principal.user_id, user.principal.user_id}
    member = actor(postgres_engine)
    share(postgres_engine, owner, member)
    approver = actor(postgres_engine)
    share(postgres_engine, owner, approver)
    with Session(postgres_engine) as session:
        session.get(BookMembership, (owner.book_id, owner.principal.user_id)).open_edits = True
        session.commit()

    for case in CASES:
        everything_else = [set(ALL_PERMISSIONS) - {permission} for permission in case.needed]
        attempts = [(case.needed, True), (set(ALL_PERMISSIONS), True)]
        attempts += [(permissions, False) for permissions in everything_else]
        for permissions, enough in attempts:
            empty = new_book(postgres_engine, owner)
            with Session(postgres_engine) as session:
                key_of_member = (owner.book_id, member.principal.user_id)
                row = session.get(BookMembership, key_of_member)
                row.role, row.active = (
                    "viewer" if case.tool == "change_member_role" else "editor",
                    True,
                )
                session.execute(
                    delete(BookRequest).where(
                        BookRequest.book_id == owner.book_id, BookRequest.kind == "remove"
                    )
                )
                session.commit()
            world = {
                "book": str(owner.book_id),
                "book_revision": revision(postgres_engine, owner.book_id),
                "bill": bill(postgres_engine, owner, note=uuid4().hex),
                "tag": tag(postgres_engine, owner, uuid4().hex),
                "account": str(account(postgres_engine, user)),
                "empty": empty,
                "empty_revision": revision(postgres_engine, empty),
                "own_book": own_book,
                "member": str(member.principal.user_id),
            }
            arguments = case.arguments(world)
            if "name" in arguments:
                arguments["name"] = uuid4().hex
            if case.writes:
                arguments["request_id"] = str(uuid4())
            if case.tool == "save_budget":
                arguments["total"] = "2"
            grant(postgres_engine, record, permissions, books)
            before = everything(postgres_engine, *users)
            value = call(client, key, case.tool, **arguments)
            allowed = enough and role in case.roles
            where = (role, case.tool, sorted(permissions), value)
            assert ("error" not in value) == allowed or "results" in value, where
            if "results" in value:
                assert (value["results"][0]["status"] == "applied") == allowed, where
            changed = everything(postgres_engine, *users) != before
            assert changed == (allowed and case.writes), where
