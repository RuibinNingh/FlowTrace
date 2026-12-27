from uuid import UUID, uuid4

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from flowtrace_server.people.models import BookActivity
from flowtrace_server.sync.models import LedgerEntry, SyncEntity
from tests.people.test_closing import balance, own_book
from tests.people.test_departure_relations import refund, upload
from tests.people.test_favors import person
from tests.people.test_people import clients, headers, invite, run_departure
from tests.sync.helpers import account, actor, epoch, expense, money, operation, push, share


def told(client, book, who, **query):
    response = client.get(f"/api/v1/books/{book}/activities", headers=headers(who), params=query)
    assert response.status_code == 200, response.text
    return response.json()


def kinds(client, book, who):
    return [row["kind"] for row in told(client, book, who, limit=100)["items"]]


def applied(engine, who, row):
    result = push(engine, who, row)[0]
    assert result["status"] == "applied", result
    return row["entity_id"]


def bill(engine, who, book, *args, **changes):
    return applied(engine, who, operation(book, "bill", expense(book, *args, **changes)))


def update(engine, who, book, identifier, payload, revision="1", **changes):
    row = operation(
        book, "bill", payload, identifier=identifier, action="update", revision=revision
    )
    return push(engine, who, row | changes)[0]


def erase(engine, who, book, identifier, revision="1"):
    return applied(
        engine,
        who,
        operation(book, "bill", {}, identifier=identifier, action="delete", revision=revision),
    )


def error(response):
    return response.json()["error"]["code"]


def restore(client, book, who, identifier):
    return client.post(
        f"/api/v1/books/{book}/deleted-bills/{identifier}/restore", headers=headers(who)
    )


def test_changes_are_told_in_words_a_member_may_know(postgres_engine, tmp_path):
    alice, bob, outsider = (actor(postgres_engine) for _ in range(3))
    book, asset = alice.book_id, account(postgres_engine, alice)
    other_asset = account(postgres_engine, alice)
    client, _ = clients(postgres_engine, tmp_path)
    with client:
        # Alone there is nobody to tell.
        bill(postgres_engine, alice, book, asset, note="一个人时")
        assert kinds(client, book, alice) == []
        invite(client, book, alice, bob)
        assert kinds(client, book, bob) == ["member.joined"]
        food = applied(
            postgres_engine,
            alice,
            operation(
                book,
                "category",
                {
                    "name": "吃饭",
                    "kind": "expense",
                    "parent_id": None,
                    "icon": "food",
                    "sort_order": 0,
                },
            ),
        )
        row = operation(book, "bill", expense(book, asset, note="午饭"))
        assert push(postgres_engine, alice, row)[0]["status"] == "applied"
        assert push(postgres_engine, alice, row)[0]["replayed"]
        changed = expense(book, asset, amount="250", note="晚饭", category_id=food)
        identifier = row["entity_id"]
        assert update(postgres_engine, alice, book, identifier, changed)["status"] == "applied"
        # Neither a refused change, nor an empty one, nor another private account is news.
        assert (
            update(postgres_engine, bob, book, identifier, changed | {"money": money("1")}, "2")[
                "status"
            ]
            == "rejected"
        )
        assert update(postgres_engine, alice, book, identifier, changed, "2")["status"] == "applied"
        moved = changed | {"account_id": str(other_asset)}
        assert update(postgres_engine, alice, book, identifier, moved, "3")["status"] == "applied"
        erase(postgres_engine, alice, book, identifier, "4")

        page = told(client, book, bob, limit=2)
        assert [item["kind"] for item in page["items"]] == ["bill.deleted", "bill.changed"]
        assert not page["items"][0]["can_restore"]
        assert told(client, book, alice)["items"][0]["can_restore"]
        parts = {change["part"]: change for change in page["items"][1]["data"]["changes"]}
        assert parts.keys() == {"money", "category", "note"}
        assert parts["money"]["from"]["amount_minor"] == "100"
        assert parts["money"]["to"]["amount_minor"] == "250"
        assert parts["category"] == {"part": "category", "from": None, "to": "吃饭"}
        assert (parts["note"]["from"], parts["note"]["to"]) == ("午饭", "晚饭")
        assert str(asset) not in str(page) and str(other_asset) not in str(page)
        rest = told(client, book, bob, before=page["next"])
        assert [item["kind"] for item in rest["items"]] == [
            "bill.added",
            "category.added",
            "member.joined",
        ]
        assert rest["next"] is None

        response = client.get(f"/api/v1/books/{book}/activities", headers=headers(outsider))
        assert response.status_code == 403


def test_payer_moves_and_requests_are_told(postgres_engine, tmp_path):
    alice, bob = actor(postgres_engine), actor(postgres_engine)
    book, private = alice.book_id, own_book(postgres_engine, alice)
    client, _ = clients(postgres_engine, tmp_path)
    with client:
        invite(client, book, alice, bob)
        mother = person(client, alice)
        paid = bill(
            postgres_engine,
            alice,
            book,
            payer={"kind": "member", "user_id": str(bob.principal.user_id)},
        )
        # Bob saves it unchanged: that is his nod.
        assert update(postgres_engine, bob, book, paid, expense(book))["status"] == "applied"
        first = told(client, book, alice)["items"][0]
        assert first["kind"] == "bill.changed"
        assert first["data"]["changes"] == [{"part": "confirmed"}]
        bill(postgres_engine, alice, book, payer={"kind": "person", "person_id": mother})
        page = told(client, book, bob)
        assert page["items"][0]["data"]["payer"] == {"kind": "person", "person_id": mother}
        assert page["persons"] == {mother: "妈妈"}

        hidden = bill(postgres_engine, alice, private, note="自己的")
        move = operation(
            private,
            "bill",
            expense(book, note="自己的"),
            identifier=hidden,
            action="update",
            revision="1",
        )
        move["move"] = {"target_scope_id": str(book), "attachment_replacements": []}
        result = push(postgres_engine, alice, move)[0]
        assert result["status"] == "applied", result
        assert kinds(client, book, bob)[0] == "bill.moved_in"
        assert told(client, private, alice)["items"] == []

        issued = client.post(
            f"/api/v1/books/{book}/invites", headers=headers(alice), json={"role": "editor"}
        ).json()
        assert client.delete(
            f"/api/v1/books/{book}/invites/{issued['id']}", headers=headers(bob)
        ).status_code in {200, 204}
        assert kinds(client, book, bob)[:2] == ["request.cancelled", "request.opened"]


def test_activity_names_follow_the_books_current_people(postgres_engine, tmp_path):
    alice, bob = actor(postgres_engine), actor(postgres_engine)
    book, private = alice.book_id, own_book(postgres_engine, alice)
    client, _ = clients(postgres_engine, tmp_path)
    with client:
        invite(client, book, alice, bob)
        mother = person(client, alice)
        payer = {"kind": "person", "person_id": mother}
        identifier = bill(postgres_engine, alice, book, payer=payer)
        assert told(client, book, bob)["persons"] == {mother: "妈妈"}
        move = {"target_scope_id": str(private), "attachment_replacements": []}
        result = update(postgres_engine, alice, book, identifier, expense(private), move=move)
        assert result["status"] == "applied", result
        renamed = client.patch(
            f"/api/v1/persons/{mother}",
            headers=headers(alice),
            json={"operation_id": str(uuid4()), "name": "仅自己可见"},
        )
        assert renamed.status_code == 200, renamed.text
        assert told(client, book, bob)["persons"] == {}
        bill(postgres_engine, alice, book, payer=payer)
        assert told(client, book, bob)["persons"] == {mother: "仅自己可见"}


def test_restore_uses_current_book_and_bill_rights_even_on_replay(postgres_engine, tmp_path):
    alice, bob, viewer = (actor(postgres_engine) for _ in range(3))
    book = alice.book_id
    share(postgres_engine, alice, viewer, role="viewer")
    share(postgres_engine, alice, bob)
    client, _ = clients(postgres_engine, tmp_path)
    with client:
        old = bill(postgres_engine, alice, book)
        erase(postgres_engine, alice, book, old)
        assert (
            client.patch(
                f"/api/v1/books/{book}/me", headers=headers(alice), json={"open_edits": True}
            ).status_code
            == 204
        )
        assert told(client, book, bob)["items"][0]["can_restore"]
        assert not told(client, book, viewer)["items"][0]["can_restore"]
        assert restore(client, book, viewer, old).status_code == 403
        assert restore(client, book, bob, old).status_code == 200
        assert (
            client.patch(
                f"/api/v1/books/{book}/me", headers=headers(alice), json={"open_edits": False}
            ).status_code
            == 204
        )
        assert error(restore(client, book, bob, old)) == "bill_not_yours"
        assert restore(client, book, alice, old).json()["replayed"]


def test_leaving_empties_the_story_of_the_bills_that_left(postgres_engine, tmp_path):
    alice, bob = actor(postgres_engine), actor(postgres_engine)
    book, asset = alice.book_id, account(postgres_engine, bob)
    client, settings = clients(postgres_engine, tmp_path)
    with client:
        invite(client, book, alice, bob)
        kept = bill(postgres_engine, alice, book, account(postgres_engine, alice), note="留下的")
        gone = bill(postgres_engine, bob, book, asset, note="带走的")
        left = client.post(
            f"/api/v1/books/{book}/leave",
            headers=headers(bob),
            json={"then": "return", "target": {"new_book_id": str(uuid4()), "name": "我的"}},
        )
        assert left.status_code == 202, left.text
        run_departure(postgres_engine, settings, UUID(left.json()["id"]))
        items = told(client, book, alice)["items"]
        assert items[0]["kind"] == "member.left"
        story = {item["entity_id"]: item["data"] for item in items if item["kind"] == "bill.added"}
        assert story[gone] == {} and story[kept]["note"] == "留下的"
        assert (
            client.get(f"/api/v1/books/{book}/activities", headers=headers(bob)).status_code == 403
        )


def test_a_deleted_bill_comes_back_once_as_the_same_expense(postgres_engine, tmp_path):
    alice, bob = actor(postgres_engine), actor(postgres_engine)
    book = alice.book_id
    asset = account(postgres_engine, alice, shared=True)
    client, _ = clients(postgres_engine, tmp_path)
    with client:
        invite(client, book, alice, bob)
        picture = upload(client, book, alice)
        tag = applied(
            postgres_engine,
            alice,
            operation(
                book, "tag", {"name": "旅行", "kind": "tag", "group_id": None, "color": "#336699"}
            ),
        )
        me = {"kind": "member", "user_id": str(alice.principal.user_id)}
        old = bill(
            postgres_engine,
            alice,
            book,
            asset,
            note="误删的",
            tag_ids=[tag],
            attachment_ids=[picture],
            payer=me,
        )
        assert error(restore(client, book, alice, old)) == "bill_not_deleted"
        before = balance(postgres_engine, asset)
        erase(postgres_engine, alice, book, old)
        assert balance(postgres_engine, asset) == before + 100
        applied(
            postgres_engine,
            alice,
            operation(book, "tag", {}, identifier=tag, action="delete", revision="1"),
        )
        assert error(restore(client, book, bob, old)) == "bill_not_yours"
        done = restore(client, book, alice, old)
        assert done.status_code == 200, done.text
        new = done.json()["bill_id"]
        assert not done.json()["replayed"] and new != old
        again = restore(client, book, alice, old).json()
        assert again == {"bill_id": new, "replayed": True}
        assert balance(postgres_engine, asset) == before
        with Session(postgres_engine) as session:
            first, second = (session.get(SyncEntity, key) for key in (old, new))
            assert second.payload["note"] == "误删的"
            assert second.payload["tag_ids"] == []
            assert second.payload["attachment_ids"] == [picture]
            for name in ("payer_user_id", "payer_confirmed", "payer_set_at", "recorded_by_user_id"):
                assert getattr(first, name) == getattr(second, name), name
            assert (
                session.scalar(
                    select(func.count()).select_from(LedgerEntry).where(LedgerEntry.bill_id == new)
                )
                == 1
            )
        items = told(client, book, bob)["items"]
        assert items[0]["kind"] == "bill.restored" and items[0]["entity_id"] == new
        assert not any(item["can_restore"] for item in told(client, book, alice)["items"])
        erase(postgres_engine, alice, book, new)
        assert error(restore(client, book, alice, old)) == "bill_already_restored"
        assert restore(client, book, alice, new).status_code == 200


def test_someone_elses_expense_and_receipts_do_not_come_back(postgres_engine, tmp_path):
    alice, bob = actor(postgres_engine), actor(postgres_engine)
    book, asset = alice.book_id, account(postgres_engine, alice)
    client, _ = clients(postgres_engine, tmp_path)
    with client:
        invite(client, book, alice, bob)
        source = bill(postgres_engine, alice, book, asset, amount="500")
        receipt = applied(
            postgres_engine, alice, operation(book, "bill", refund(book, asset, source, "100"))
        )
        erase(postgres_engine, alice, book, receipt)
        assert error(restore(client, book, alice, receipt)) == "restore_not_supported"
        assert error(restore(client, book, alice, uuid4())) == "not_found"
        erase(postgres_engine, alice, book, source, "3")
        assert error(restore(client, book, bob, source)) == "bill_not_yours"
        assert restore(client, book, alice, source).status_code == 200


def test_lines_stay_small_and_ordered(postgres_engine, tmp_path):
    alice, bob = actor(postgres_engine), actor(postgres_engine)
    book = alice.book_id
    client, _ = clients(postgres_engine, tmp_path)
    with client:
        invite(client, book, alice, bob)
        long = "很长的备注" * 390
        identifier = bill(postgres_engine, alice, book, note=long)
        changed = expense(book, note="改" + long, amount="7", business_date="2026-10-01")
        assert update(postgres_engine, alice, book, identifier, changed)["status"] == "applied"
        with Session(postgres_engine) as session:
            sequence = session.scalars(
                select(BookActivity.seq)
                .where(BookActivity.book_id == book)
                .order_by(BookActivity.seq)
            ).all()
            assert sequence == [1, 2, 3]


def test_an_older_client_hears_a_refusal_it_can_settle(postgres_engine, tmp_path):
    alice, bob = actor(postgres_engine), actor(postgres_engine)
    book = alice.book_id
    client, _ = clients(postgres_engine, tmp_path)
    with client:
        invite(client, book, alice, bob)
        identifier = bill(
            postgres_engine,
            alice,
            book,
            payer={"kind": "member", "user_id": str(alice.principal.user_id)},
        )
        body = {
            "protocol_version": 1,
            "client_id": str(bob.principal.client_id),
            "sync_epoch": epoch(postgres_engine),
            "operations": [
                operation(
                    book,
                    "bill",
                    expense(book, amount="1"),
                    identifier=identifier,
                    action="update",
                    revision="1",
                )
            ],
        }
        # The stored receipt stays the same; only the wording depends on who asks.
        for query, status, code in (
            ("", 409, "revision_conflict"),
            ("?answers=2", 403, "bill_not_yours"),
            ("", 409, "revision_conflict"),
        ):
            response = client.post(f"/api/v1/sync/push{query}", headers=headers(bob), json=body)
            assert (response.status_code, error(response)) == (status, code)
