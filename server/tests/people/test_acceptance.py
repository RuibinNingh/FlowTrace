"""Cross-feature acceptance for the shared-book backend."""

from concurrent.futures import ThreadPoolExecutor
from io import BytesIO
from threading import Barrier
from uuid import UUID, uuid4

import pytest
from PIL import Image
from sqlalchemy.orm import Session

from flowtrace_server.auth.models import User
from flowtrace_server.books.models import BookMembership
from flowtrace_server.sync.models import SyncEntity
from tests.people.test_activities import bill, told
from tests.people.test_closing import own_book
from tests.people.test_favors import person
from tests.people.test_people import clients, headers, invite, run_departure
from tests.sync.helpers import actor, revoke, share


def test_profile_version_and_avatar_visibility(postgres_engine, tmp_path):
    alice, viewer = actor(postgres_engine), actor(postgres_engine)
    share(postgres_engine, alice, viewer, role="viewer")
    client, _ = clients(postgres_engine, tmp_path)
    identifier = alice.principal.user_id
    path = f"/api/v1/users/{identifier}/avatar"
    with client:
        with Session(postgres_engine) as session:
            previous = session.get(User, identifier).profile_version
        start = Barrier(2)

        def rename(name):
            start.wait(timeout=10)
            return client.patch(
                "/api/v1/users/me", headers=headers(alice), json={"display_name": name}
            ).status_code

        with ThreadPoolExecutor(max_workers=2) as pool:
            assert list(pool.map(rename, ["小满", "阿宁"])) == [200, 200]
        with Session(postgres_engine) as session:
            assert session.get(User, identifier).profile_version == previous + 2

        def upload(data, media="image/png"):
            return client.put(
                "/api/v1/users/me/avatar",
                headers=headers(alice) | {"Content-Type": media},
                content=data,
            )

        still, animated = BytesIO(), BytesIO()
        image = Image.new("RGB", (120, 80), "green")
        metadata = Image.Exif()
        metadata[270] = "synthetic-private-location"
        image.save(still, format="JPEG", exif=metadata)
        image.save(
            animated,
            format="PNG",
            save_all=True,
            append_images=[Image.new("RGB", image.size, "blue")],
        )
        assert upload(still.getvalue()).status_code == 415
        assert upload(animated.getvalue()).status_code == 422
        assert upload(b"x" * (1024 * 1024 + 1)).status_code == 413
        assert upload(still.getvalue(), "image/jpeg").status_code == 200
        picture = client.get(path, headers=headers(viewer))
        assert picture.status_code == 200 and len(picture.content) <= 65536
        assert b"synthetic-private-location" not in picture.content
        with Image.open(BytesIO(picture.content)) as cleaned:
            assert cleaned.format == "WEBP" and cleaned.size == (256, 256)
            assert not cleaned.getexif()
        revoke(postgres_engine, alice, viewer)
        assert client.get(path, headers=headers(viewer)).status_code == 404


def test_two_invites_race_to_join_and_only_one_gets_in(postgres_engine, tmp_path):
    alice, bob, carol = (actor(postgres_engine) for _ in range(3))
    client, _ = clients(postgres_engine, tmp_path)
    url = f"/api/v1/books/{alice.book_id}"
    start = Barrier(2)
    with client:
        tokens = [
            client.post(f"{url}/invites", headers=headers(alice), json={"role": "editor"}).json()[
                "token"
            ]
            for _ in range(2)
        ]

        def join(user, token):
            start.wait(timeout=10)
            return client.post("/api/v1/books/join", headers=headers(user), json={"token": token})

        with ThreadPoolExecutor(max_workers=2) as pool:
            responses = list(pool.map(join, [bob, carol], tokens))
        assert sorted(r.status_code for r in responses) == [200, 409]
        waiting = next(r for r in responses if r.status_code == 409)
        assert waiting.json()["error"]["code"] == "book_invite_waiting"
        with Session(postgres_engine) as session:
            joined = [
                session.get(BookMembership, (alice.book_id, member.principal.user_id))
                for member in (bob, carol)
            ]
            assert sum(bool(row and row.active) for row in joined) == 1
        assert [item["kind"] for item in told(client, alice.book_id, alice)["items"]] == [
            "request.opened",
            "member.joined",
        ]


@pytest.mark.parametrize("existing", [True, False])
def test_proxy_cutoff_and_personal_totals_survive_leaving(postgres_engine, tmp_path, existing):
    alice, bob = actor(postgres_engine), actor(postgres_engine)
    book = alice.book_id
    target = own_book(postgres_engine, alice) if existing else uuid4()
    client, settings = clients(postgres_engine, tmp_path)
    url = f"/api/v1/books/{book}"
    with client:
        invite(client, book, alice, bob)
        me = {"kind": "member", "user_id": str(alice.principal.user_id)}
        accepted = bill(postgres_engine, bob, book, payer=me)
        for consent in [True, False]:
            response = client.patch(f"{url}/me", headers=headers(alice), json={"proxy": consent})
            assert response.status_code == 204
        pending = bill(postgres_engine, bob, book, payer=me)
        unknown = bill(postgres_engine, alice, book, payer={"kind": "unknown"})
        named = bill(
            postgres_engine,
            alice,
            book,
            payer={"kind": "person", "person_id": person(client, alice)},
        )
        with Session(postgres_engine) as session:
            assert session.get(SyncEntity, UUID(accepted)).revision == 1
        destination = (
            {"book_id": str(target)} if existing else {"new_book_id": str(target), "name": "我的"}
        )
        left = client.post(
            f"{url}/leave", headers=headers(alice), json={"then": "return", "target": destination}
        )
        assert left.status_code == 202, left.text
        departure = left.json()["id"]
        run_departure(postgres_engine, settings, UUID(departure))
        snapshots = client.get(f"{url}/departures/{departure}/bills", headers=headers(bob)).json()
        assert {row["bill_id"] for row in snapshots["items"]} == {accepted, unknown, named}
        with Session(postgres_engine) as session:
            kept = session.get(SyncEntity, UUID(pending))
            assert kept.scope_id == book and not kept.payer_confirmed
            mine = session.get(SyncEntity, UUID(accepted))
            assert mine.scope_id == target and mine.payer_confirmed
            assert not mine.payload["flags"]["exclude_from_statistics"]
            for identifier in [unknown, named]:
                row = session.get(SyncEntity, UUID(identifier))
                assert row.scope_id == target
                assert row.payload["flags"]["exclude_from_statistics"]
                assert row.payload["flags"]["exclude_from_budget"]
