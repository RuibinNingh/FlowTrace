import io
import json
from datetime import datetime
from pathlib import Path
from uuid import UUID, uuid4

from fastapi.testclient import TestClient
from PIL import Image
from sqlalchemy import select
from sqlalchemy.orm import Session

from flowtrace_server.auth.models import User, UserSession
from flowtrace_server.auth.service import issue_session
from flowtrace_server.books.models import BookMembership
from flowtrace_server.config import Settings
from flowtrace_server.domain.attribution import allowed, counts_for_payer
from flowtrace_server.jobs.models import BackgroundJob
from flowtrace_server.main import create_app
from flowtrace_server.people.models import BookDeparture
from flowtrace_server.sync.models import SyncEntity
from flowtrace_server.worker.runtime import Worker
from tests.sync.helpers import account, actor, expense, operation, push


def headers(user):
    return {"Authorization": "Bearer " + user.token}


def clients(engine, tmp_path):
    settings = Settings(_env_file=None, environment="test", data_directory=tmp_path)
    app = create_app(settings)
    app.state.engine = engine
    return TestClient(app), settings


def fixture_cases():
    return json.loads(
        (
            Path(__file__).resolve().parents[3] / "contracts/fixtures/ledger/attribution-cases.json"
        ).read_text()
    )


def test_shared_attribution_examples():
    cases = fixture_cases()
    keys = {name: uuid4() for name in ("owner", "payer", "recorder", "observer")}
    for example in cases["bill_rights"]:
        result = allowed(
            private_owners={keys[example["private_account_owner"]]}
            if example["private_account_owner"]
            else set(),
            payer=keys.get(example["payer"]),
            payer_confirmed=example["payer_confirmed"],
            recorded_by=keys.get(example["recorded_by"]),
            members={keys[key]: value for key, value in example["members"].items()},
        )
        for part in ("money", "notes"):
            expected = example[part]
            assert getattr(result, part) == (
                None if expected == "everyone" else {keys[key] for key in expected}
            ), (example["name"], part)

    def convert(value):
        return datetime.fromisoformat(value) if value else None

    for case in cases["proxy_consent"]:
        assert (
            counts_for_payer(
                case["confirmed"],
                case["consent"],
                convert(case["cutoff"]),
                convert(case["payer_set_at"]),
            )
            is case["counts"]
        )


def invite(client, book, inviter, receiver, approver=None):
    issued = client.post(
        f"/api/v1/books/{book}/invites", headers=headers(inviter), json={"role": "editor"}
    )
    assert issued.status_code == 201, issued.text
    result = issued.json()
    if approver is not None:
        assert result["waiting"]
        pending = client.post(
            "/api/v1/books/join", headers=headers(receiver), json={"token": result["token"]}
        )
        assert (
            pending.status_code == 409 and pending.json()["error"]["code"] == "book_invite_waiting"
        )
        people = client.get("/api/v1/people", headers=headers(approver)).json()
        approvals = next(
            item["requests"] for item in people["books"] if item["book_id"] == str(book)
        )
        request_id = next(row["id"] for row in approvals if row["invite_id"] == result["id"])
        assert (
            client.post(
                f"/api/v1/books/{book}/requests/{request_id}/answer",
                headers=headers(inviter),
                json={"approve": True},
            ).status_code
            == 403
        )
        approved = client.post(
            f"/api/v1/books/{book}/requests/{request_id}/answer",
            headers=headers(approver),
            json={"approve": True},
        )
        assert approved.status_code == 204, approved.text
    else:
        assert not result["waiting"]
    joined = client.post(
        "/api/v1/books/join", headers=headers(receiver), json={"token": result["token"]}
    )
    assert joined.status_code == 200, joined.text


def run_departure(engine, settings, departure_id):
    worker = Worker(engine, settings)
    try:
        for _ in range(15):
            assert worker.run_once()
            with Session(engine) as session:
                failed = session.scalar(
                    select(BackgroundJob).where(
                        BackgroundJob.kind == "book_leave",
                        BackgroundJob.payload["departure_id"].astext == str(departure_id),
                        BackgroundJob.status.in_(["failed", "retry_wait"]),
                    )
                )
                assert failed is None, failed and failed.error_code
                record = session.get(BookDeparture, departure_id)
                if record.state == "done":
                    return
    finally:
        worker.close()
    raise AssertionError("departure did not finish")


def test_member_approval_profiles_people_and_notifications(postgres_engine, tmp_path):
    alice, bob, carol, stranger = (actor(postgres_engine) for _ in range(4))
    book = alice.book_id
    client, _ = clients(postgres_engine, tmp_path)
    with client:
        invite(client, book, alice, bob)
        invite(client, book, bob, carol, approver=alice)
        version = client.get("/api/v1/sync/notify?timeout=0", headers=headers(bob)).json()["token"]
        result = client.patch(
            "/api/v1/users/me", headers=headers(alice), json={"display_name": " Alice "}
        )
        assert result.status_code == 200 and result.json()["display_name"] == "Alice"
        updated = client.get(f"/api/v1/sync/notify?timeout=0&after={version}", headers=headers(bob))
        assert updated.json()["changed"]
        image = io.BytesIO()
        Image.new("RGB", (512, 250), "green").save(image, format="PNG")
        result = client.put(
            "/api/v1/users/me/avatar",
            headers=headers(alice) | {"Content-Type": "image/png"},
            content=image.getvalue(),
        )
        assert result.status_code == 200, result.text
        path = f"/api/v1/users/{alice.principal.user_id}/avatar"
        image_response = client.get(path, headers=headers(bob))
        assert (
            image_response.status_code == 200
            and image_response.headers["cache-control"] == "no-store"
        )
        assert Image.open(io.BytesIO(image_response.content)).size == (256, 256)
        assert client.get(path, headers=headers(stranger)).status_code == 404

        person_id = uuid4()
        command = {
            "id": str(person_id),
            "name": "Friend",
            "operation_id": str(uuid4()),
            "linked_user_id": str(bob.principal.user_id),
        }
        created = client.post("/api/v1/persons", headers=headers(alice), json=command)
        assert created.status_code == 201, created.text
        assert (
            client.post("/api/v1/persons", headers=headers(alice), json=command).json()
            == created.json()
        )
        payer = {"kind": "person", "person_id": str(person_id)}
        bill = operation(book, "bill", expense(book, payer=payer))
        assert push(postgres_engine, alice, bill)[0]["status"] == "applied"
        people = client.get("/api/v1/people", headers=headers(bob)).json()
        persons = next(item["persons"] for item in people["books"] if item["book_id"] == str(book))
        assert persons == [
            {"id": str(person_id), "name": "Friend", "of_user_id": str(alice.principal.user_id)}
        ]
        result = client.get(f"/api/v1/people?after={people['version']}", headers=headers(bob))
        assert result.json() == {"version": people["version"], "changed": False}


def test_proxy_acceptance_and_legacy_edit_preserves_payer(postgres_engine, tmp_path):
    alice, bob, carol = (actor(postgres_engine) for _ in range(3))
    book = alice.book_id
    client, _ = clients(postgres_engine, tmp_path)
    with client:
        invite(client, book, alice, bob)
        invite(client, book, alice, carol, approver=bob)
        payer = {"kind": "member", "user_id": str(bob.principal.user_id)}
        created = operation(book, "bill", expense(book, payer=payer))
        assert push(postgres_engine, alice, created)[0]["status"] == "applied"
        bill_id = UUID(created["entity_id"])
        edited = operation(
            book,
            "bill",
            expense(book, note="legacy format"),
            identifier=bill_id,
            action="update",
            revision="1",
        )
        assert push(postgres_engine, alice, edited)[0]["status"] == "applied"
        accept = operation(
            book,
            "bill",
            expense(book, note="legacy format"),
            identifier=bill_id,
            action="update",
            revision="2",
        )
        assert push(postgres_engine, bob, accept)[0]["status"] == "applied"
        denied = operation(
            book,
            "bill",
            expense(book, amount="200", note="legacy format"),
            identifier=bill_id,
            action="update",
            revision="3",
        )
        rejection = push(postgres_engine, alice, denied)[0]
        assert rejection["error"]["code"] == "bill_not_yours"
        assert rejection["error"]["part"] == "money"
        final = client.get(f"/api/v1/books/{book}/attributions", headers=headers(carol)).json()
        assert final["items"][0]["attribution"]["payer"] == payer
        assert final["items"][0]["attribution"]["payer_confirmed"]


def test_exit_returns_same_bill_keeps_balance_and_snapshot(postgres_engine, tmp_path):
    alice, bob = (actor(postgres_engine) for _ in range(2))
    book = alice.book_id
    alice_account = account(postgres_engine, alice)
    client, settings = clients(postgres_engine, tmp_path)
    with client:
        invite(client, book, alice, bob)
        created = operation(
            book, "bill", expense(book, alice_account, amount="400", note="exit sample")
        )
        assert push(postgres_engine, alice, created)[0]["status"] == "applied"
        bill_id = UUID(created["entity_id"])
        with Session(postgres_engine) as session:
            old_balance = session.get(SyncEntity, alice_account).balance_minor
        target = uuid4()
        response = client.post(
            f"/api/v1/books/{book}/leave",
            headers=headers(alice),
            json={"then": "return", "target": {"new_book_id": str(target), "name": "Personal"}},
        )
        assert response.status_code == 202, response.text
        departure = UUID(response.json()["id"])
        run_departure(postgres_engine, settings, departure)
        snapshots = client.get(
            f"/api/v1/books/{book}/departures/{departure}/bills", headers=headers(bob)
        )
        assert snapshots.status_code == 200, snapshots.text
        snapshot = snapshots.json()["items"][0]
        assert snapshot["bill_id"] == str(bill_id)
        assert snapshot["data"]["note"] == "exit sample"
        assert "account_id" not in snapshot["data"]
        assert (
            client.get(
                f"/api/v1/books/{book}/departures/{departure}/bills", headers=headers(alice)
            ).status_code
            == 403
        )
        with Session(postgres_engine) as session:
            assert session.get(SyncEntity, alice_account).balance_minor == old_balance
            assert session.get(SyncEntity, bill_id).scope_id == target
            assert session.get(BookMembership, (book, bob.principal.user_id)).role == "owner"


def test_wipe_requires_password_and_preserves_balance(postgres_engine, tmp_path):
    alice, bob = (actor(postgres_engine) for _ in range(2))
    book = alice.book_id
    asset = account(postgres_engine, alice)
    client, settings = clients(postgres_engine, tmp_path)
    with client:
        invite(client, book, alice, bob)
        created = operation(book, "bill", expense(book, asset, amount="900"))
        assert push(postgres_engine, alice, created)[0]["status"] == "applied"
        failed = client.post(
            f"/api/v1/books/{book}/leave",
            headers=headers(alice),
            json={"then": "wipe", "password": "incorrect"},
        )
        assert failed.status_code == 403, failed.text
        done = client.post(
            f"/api/v1/books/{book}/leave",
            headers=headers(alice),
            json={"then": "wipe", "password": "Synthetic-password-2026-only"},
        )
        assert done.status_code == 202, done.text
        run_departure(postgres_engine, settings, UUID(done.json()["id"]))
        with Session(postgres_engine) as session:
            assert session.get(SyncEntity, asset).balance_minor == 99_100
            assert session.get(SyncEntity, UUID(created["entity_id"])).deleted
            adjustments = list(
                session.scalars(
                    select(SyncEntity).where(
                        SyncEntity.recorded_by_user_id == alice.principal.user_id,
                        SyncEntity.payload["bill_type"].astext == "balance_adjustment",
                    )
                )
            )
            assert len(adjustments) == 1
            assert adjustments[0].payload["flags"]["exclude_from_statistics"]


def test_password_change_keeps_this_session_and_optionally_ends_ai_keys(postgres_engine, tmp_path):
    owner = actor(postgres_engine)
    other = actor(postgres_engine, existing_user=owner.principal.user_id)
    with Session(postgres_engine) as session, session.begin():
        user = session.get(User, owner.principal.user_id)
        key, _ = issue_session(session, user, uuid4(), "Synthetic AI key", "mcp")
        key_id = key.id

    client, _ = clients(postgres_engine, tmp_path)
    path = "/api/v1/users/me/password"
    auth = headers(owner)
    first_password = "Changed-password-for-tests-1"
    second_password = "Changed-password-for-tests-2"
    with client:
        first = client.post(
            path,
            headers=auth,
            json={
                "current_password": "Synthetic-password-2026-only",
                "new_password": first_password,
            },
        )
        assert first.status_code == 200 and first.json()["active_ai_keys"] == 1
        assert client.get("/api/v1/users/me", headers=headers(other)).status_code == 401
        assert client.get("/api/v1/users/me", headers=auth).status_code == 200
        second = client.post(
            path,
            headers=auth,
            json={
                "current_password": first_password,
                "new_password": second_password,
                "stop_ai_keys": True,
            },
        )
        assert second.status_code == 200 and second.json()["active_ai_keys"] == 0
        assert client.get("/api/v1/users/me", headers=auth).status_code == 200
    with Session(postgres_engine) as session:
        assert session.get(UserSession, key_id).revoked_at is not None
