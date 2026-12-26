from uuid import UUID, uuid4

import pytest
from sqlalchemy import select, text
from sqlalchemy.orm import Session

from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.models import AdminRole, User
from flowtrace_server.auth.service import verify_password
from flowtrace_server.backups.service import _verify_balances
from flowtrace_server.books.models import Book, BookMembership
from flowtrace_server.jobs.models import BackgroundJob
from flowtrace_server.people.closing import closed_register
from flowtrace_server.people.models import DepartedBill, Person
from flowtrace_server.sync.models import SyncChange, SyncEntity
from flowtrace_server.tools.replay_closures import replay_closures
from flowtrace_server.worker.runtime import Worker
from tests.people.test_departure_relations import refund, upload
from tests.people.test_people import clients, headers, invite
from tests.sync.helpers import account, actor, expense, operation, push

PASSWORD = "Synthetic-password-2026-only"


def username(engine, who):
    with Session(engine) as session:
        return session.get(User, who.principal.user_id).username


def close(client, engine, who, *, password=PASSWORD, name=None):
    return client.post(
        "/api/v1/users/me/close",
        headers=headers(who),
        json={"password": password, "confirm_username": name or username(engine, who)},
    )


def work(engine, settings, *users, limit=200):
    """Run the queue until these accounts are closed, without waiting for delays."""
    worker = Worker(engine, settings)
    try:
        for _ in range(limit):
            with Session(engine) as session, session.begin():
                session.execute(
                    text(
                        "UPDATE background_jobs SET available_at = now() - interval '1 second' "
                        "WHERE status = 'pending'"
                    )
                )
                bad = session.scalar(
                    select(BackgroundJob.error_code).where(
                        BackgroundJob.owner_user_id.in_([row.principal.user_id for row in users]),
                        BackgroundJob.status.in_(["failed", "retry_wait", "cancelled"]),
                    )
                )
                assert bad is None, bad
                if all(session.get(User, row.principal.user_id).closed_at for row in users):
                    return
            worker.run_once()
    finally:
        worker.close()
    raise AssertionError("closing did not finish")


def everything(engine):
    """Every row of every table as text."""
    with engine.connect() as connection:
        tables = connection.execute(
            text("SELECT tablename FROM pg_tables WHERE schemaname = 'public'")
        ).scalars()
        return {
            table: connection.execute(text(f'SELECT t::text FROM "{table}" t')).scalars().all()
            for table in tables.all()
        }


def leftovers(engine, *words):
    return [
        (table, word)
        for table, rows in everything(engine).items()
        for word in words
        if any(word in row for row in rows)
    ]


def own_book(engine, who, name="自己的"):
    row = operation(
        who.principal.user_id,
        "book",
        {"name": name, "currency": "CNY", "timezone": "Asia/Shanghai", "month_start_day": 1},
    )
    result = push(engine, who, row)[0]
    assert result["status"] == "applied", result
    return UUID(row["entity_id"])


def balance(engine, identifier):
    with Session(engine) as session:
        return session.get(SyncEntity, identifier).balance_minor


def test_closing_leaves_nothing_of_the_person_and_nobody_elses_money_moves(
    postgres_engine, tmp_path
):
    alice, bob = actor(postgres_engine), actor(postgres_engine)
    book, private = alice.book_id, own_book(postgres_engine, alice, "秘密账本")
    asset, bob_asset = account(postgres_engine, alice), account(postgres_engine, bob)
    client, settings = clients(postgres_engine, tmp_path)
    me, name = headers(alice), username(postgres_engine, alice)
    with client:
        assert (
            client.patch(
                "/api/v1/users/me", headers=me, json={"display_name": "秘密昵称"}
            ).status_code
            == 200
        )
        invite(client, book, alice, bob)
        person = str(uuid4())
        assert client.post(
            "/api/v1/persons",
            headers=me,
            json={"operation_id": str(uuid4()), "id": person, "name": "秘密妈妈"},
        ).status_code in {200, 201}
        rows = [
            operation(
                book,
                "bill",
                expense(
                    book, asset, note="秘密归我的", attachment_ids=[upload(client, book, alice)]
                ),
            ),
            operation(
                book,
                "bill",
                expense(
                    book,
                    note="秘密妈妈付的",
                    payer={"kind": "person", "person_id": person},
                ),
            ),
            operation(private, "bill", expense(private, asset, note="秘密私账", amount="500")),
        ]
        for row in rows:
            result = push(postgres_engine, alice, row)[0]
            assert result["status"] == "applied", result
        deleted = operation(book, "bill", expense(book, asset, note="秘密删掉的"))
        assert push(postgres_engine, alice, deleted)[0]["status"] == "applied"
        gone = operation(
            book,
            "bill",
            {},
            identifier=deleted["entity_id"],
            action="delete",
            revision="1",
        )
        result = push(postgres_engine, alice, gone)[0]
        assert result["status"] == "applied", result
        kept = operation(book, "bill", expense(book, bob_asset, note="阿宁的饭", amount="70"))
        assert push(postgres_engine, bob, kept)[0]["status"] == "applied"
        # Bob has marked her as one of his own people.
        linked = client.post(
            "/api/v1/persons",
            headers=headers(bob),
            json={
                "operation_id": str(uuid4()),
                "id": str(uuid4()),
                "name": "同事",
                "linked_user_id": str(alice.principal.user_id),
            },
        )
        assert linked.status_code in {200, 201}, linked.text
        before = balance(postgres_engine, bob_asset)

        preview = client.get("/api/v1/users/me/close", headers=me)
        assert preview.status_code == 200, preview.text
        found = {row["book_id"]: row for row in preview.json()["books"]}
        assert found[str(book)]["result"] == "leave" and found[str(book)]["bill_count"] == 2
        assert found[str(private)]["result"] == "erase" and found[str(private)]["bill_count"] == 1
        assert preview.json()["account_count"] == 1 and preview.json()["blocked"] is None

        wrong = close(client, postgres_engine, alice, name="someone-else")
        assert wrong.status_code == 422 and wrong.json()["error"]["code"] == "close_name_mismatch"
        wrong = close(client, postgres_engine, alice, password="not the password at all")
        assert wrong.status_code == 403
        started = close(client, postgres_engine, alice)
        assert started.status_code == 202, started.text
        assert client.get("/api/v1/users/me/close", headers=me).status_code == 401
        with Session(postgres_engine) as session, pytest.raises(ApiError):
            verify_password(session, name, PASSWORD)

        work(postgres_engine, settings, alice)

        people = client.get("/api/v1/people", headers=headers(bob)).json()
        shown = next(row for row in people["books"] if row["book_id"] == str(book))
        closed = next(
            row for row in shown["members"] if row["user_id"] == str(alice.principal.user_id)
        )
        assert closed["state"] == "closed" and closed["name"] is closed["username"] is None
        departure = shown["departures"][0]
        page = client.get(
            f"/api/v1/books/{book}/departures/{departure['id']}/bills", headers=headers(bob)
        ).json()
        assert sorted(row["data"]["note"] for row in page["items"]) == [
            "秘密妈妈付的",
            "秘密归我的",
        ]
        assert all(row["person_name"] is None for row in page["items"])

    assert balance(postgres_engine, bob_asset) == before
    with Session(postgres_engine) as session:
        user = session.get(User, alice.principal.user_id)
        assert user.username.startswith("closed-") and not user.enabled
        assert session.get(SyncEntity, UUID(kept["entity_id"])).deleted is False
        assert session.scalar(select(Person.linked_user_id).where(Person.name == "同事")) is None
        assert session.get(Book, private).name == ""
        snapshots = session.scalar(select(DepartedBill.id).where(DepartedBill.book_id == book))
        assert snapshots is not None
        # The only place that may still hold the notes is the snapshot of the shared book.
        session.execute(text("DELETE FROM departed_bills"))
        session.commit()
    assert leftovers(postgres_engine, "秘密", name) == []
    assert closed_register(tmp_path) == [alice.principal.user_id]
    with postgres_engine.connect() as connection:
        _verify_balances(connection.connection.driver_connection)


def test_two_people_closing_the_same_book_end_the_same_way(postgres_engine, tmp_path):
    alice, bob = actor(postgres_engine), actor(postgres_engine)
    book = alice.book_id
    assets = [account(postgres_engine, who) for who in (alice, bob)]
    client, settings = clients(postgres_engine, tmp_path / "data")
    with client:
        invite(client, book, alice, bob)
        for who, asset in zip((alice, bob), assets, strict=True):
            for _ in range(12):
                row = operation(book, "bill", expense(book, asset, note="秘密"))
                assert push(postgres_engine, who, row)[0]["status"] == "applied"
        assert close(client, postgres_engine, alice).status_code == 202
        assert close(client, postgres_engine, bob).status_code == 202
        work(postgres_engine, settings, alice, bob)
    assert leftovers(postgres_engine, "秘密") == []
    with Session(postgres_engine) as session:
        assert session.scalar(select(SyncEntity.id).where(SyncEntity.scope_id == book)) is None
        assert (
            session.scalar(
                select(BookMembership.user_id).where(
                    BookMembership.book_id == book, BookMembership.active.is_(True)
                )
            )
            is None
        )


def test_refund_across_books_is_freed_and_shared_account_keeps_its_money(postgres_engine, tmp_path):
    alice, bob = actor(postgres_engine), actor(postgres_engine)
    book = alice.book_id
    client, settings = clients(postgres_engine, tmp_path)
    asset, bob_asset = account(postgres_engine, alice), account(postgres_engine, bob)
    with client:
        invite(client, book, alice, bob)
        opened = client.patch(
            f"/api/v1/books/{book}/me", headers=headers(alice), json={"open_edits": True}
        )
        assert opened.status_code == 204
        common = account(postgres_engine, alice, shared=True)
        moved = operation(
            book,
            "bill",
            expense(
                book,
                amount="300",
                bill_type="transfer",
                from_account_id=str(asset),
                to_account_id=str(common),
            ),
        )
        result = push(postgres_engine, alice, moved)[0]
        assert result["status"] == "applied", result
        payer = {"kind": "member", "user_id": str(alice.principal.user_id)}
        source = operation(book, "bill", expense(book, amount="500", payer=payer))
        assert push(postgres_engine, alice, source)[0]["status"] == "applied"
        # A refund of something in her own book that went into the shared account.
        private = own_book(postgres_engine, alice)
        own = operation(private, "bill", expense(private, asset, amount="90", note="秘密"))
        assert push(postgres_engine, alice, own)[0]["status"] == "applied"
        into_common = operation(book, "bill", refund(book, common, own["entity_id"], "90"))
        result = push(postgres_engine, alice, into_common)[0]
        assert result["status"] == "applied", result
        back = operation(book, "bill", refund(book, bob_asset, source["entity_id"], "40"))
        assert push(postgres_engine, bob, back)[0]["status"] == "applied"
        before = balance(postgres_engine, common), balance(postgres_engine, bob_asset)
        assert close(client, postgres_engine, alice).status_code == 202
        work(postgres_engine, settings, alice)
    assert (balance(postgres_engine, common), balance(postgres_engine, bob_asset)) == before
    with Session(postgres_engine) as session:
        receipt = session.get(SyncEntity, UUID(back["entity_id"]))
        assert receipt.payload["bill_type"] == "income" and not receipt.deleted
        receipt = session.get(SyncEntity, UUID(into_common["entity_id"]))
        assert receipt.payload["bill_type"] == "income" and not receipt.deleted
        assert session.get(SyncEntity, UUID(own["entity_id"])) is None
        assert session.get(SyncEntity, UUID(moved["entity_id"])).deleted is False
        shell = session.get(SyncEntity, asset)
        assert shell.payload["name"] == "" and shell.balance_minor == -300
        events = session.scalars(
            select(SyncChange).where(SyncChange.entity_id == UUID(source["entity_id"]))
        ).all()
        assert events and all(row.deleted and row.data is None for row in events)
    with postgres_engine.connect() as connection:
        _verify_balances(connection.connection.driver_connection)


def test_last_owner_cannot_close_and_restored_accounts_close_again(postgres_engine, tmp_path):
    alice, bob = actor(postgres_engine), actor(postgres_engine)
    client, settings = clients(postgres_engine, tmp_path)
    with Session(postgres_engine) as session:
        session.execute(text("DELETE FROM admin_roles"))
        for role in ("server_owner", "service_admin", "recovery_admin"):
            session.add(AdminRole(user_id=alice.principal.user_id, role=role))
        session.commit()
    with client:
        blocked = client.get("/api/v1/users/me/close", headers=headers(alice)).json()["blocked"]
        assert blocked in {"last_admin_protected", "last_owner_protected"}
        refused = close(client, postgres_engine, alice)
        assert refused.status_code == 409 and refused.json()["error"]["code"] == blocked
        assert close(client, postgres_engine, bob).status_code == 202
        work(postgres_engine, settings, bob)
    with Session(postgres_engine) as session:
        # What an older backup would look like: the same number, open again.
        user = session.get(User, bob.principal.user_id)
        user.closed_at = user.closing_at = None
        user.enabled, user.username = True, "restored_" + uuid4().hex
        session.commit()
        old_name = user.username
    assert replay_closures(postgres_engine, tmp_path) == 1
    work(postgres_engine, settings, bob)
    assert leftovers(postgres_engine, old_name) == []
    assert replay_closures(postgres_engine, tmp_path) == 0
    assert closed_register(tmp_path) == [bob.principal.user_id]
