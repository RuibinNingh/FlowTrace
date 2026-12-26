from hashlib import sha256
from io import BytesIO
from uuid import UUID, uuid4

from PIL import Image
from sqlalchemy import select
from sqlalchemy.orm import Session

from flowtrace_server.people.models import BookDeparture
from flowtrace_server.sync.models import SyncEntity
from flowtrace_server.worker.runtime import Worker
from tests.people.test_people import clients, headers, invite, run_departure
from tests.sync.helpers import account, actor, expense, operation, push


def upload(client, book, owner):
    image = BytesIO()
    Image.new("RGB", (32, 32), "blue").save(image, format="PNG")
    body = image.getvalue()
    attachment = str(uuid4())
    base = "/api/v1/attachments/uploads"
    auth = headers(owner)
    response = client.post(
        base,
        headers=auth,
        json={
            "attachment_id": attachment,
            "scope_id": str(book),
            "media_type": "image/png",
            "sha256": sha256(body).hexdigest(),
            "size_bytes": len(body),
        },
    )
    assert response.status_code == 201, response.text
    path = f"{base}/{response.json()['upload_id']}"
    assert client.put(path + "/content", headers=auth, content=body).status_code == 200
    assert client.post(path + "/complete", headers=auth).status_code == 200
    return attachment


def refund(book, asset, source, value):
    return expense(
        book,
        asset,
        amount=value,
        bill_type="refund",
        allocations=[
            {
                "source_bill_id": source,
                "source_amount_minor": value,
                "receipt_amount_minor": value,
                "rate": None,
            }
        ],
    )


def test_remove_revokes_immediately_and_worker_resumes_with_refunds_and_image(
    postgres_engine,
    tmp_path,
):
    alice, bob, carol = [actor(postgres_engine) for _ in range(3)]
    book = alice.book_id
    alice_asset, bob_asset = account(postgres_engine, alice), account(postgres_engine, bob)
    client, settings = clients(postgres_engine, tmp_path)
    with client:
        invite(client, book, alice, bob)
        invite(client, book, alice, carol, approver=bob)
        image = upload(client, book, alice)
        old_image = client.get(f"/api/v1/attachments/{image}/content", headers=headers(alice))
        assert old_image.status_code == 200

        source_id, same_id, cross_id = UUID(int=1), UUID(int=100), UUID(int=101)
        assert (
            client.patch(
                f"/api/v1/books/{book}/me", headers=headers(alice), json={"open_edits": True}
            ).status_code
            == 204
        )
        payer = {"kind": "member", "user_id": str(alice.principal.user_id)}
        source = operation(
            book,
            "bill",
            expense(book, amount="500", attachment_ids=[image], payer=payer),
            identifier=source_id,
        )
        assert push(postgres_engine, alice, source)[0]["status"] == "applied"
        same = operation(
            book, "bill", refund(book, alice_asset, str(source_id), "60"), identifier=same_id
        )
        cross = operation(
            book, "bill", refund(book, bob_asset, str(source_id), "40"), identifier=cross_id
        )
        assert push(postgres_engine, alice, same)[0]["status"] == "applied"
        assert push(postgres_engine, bob, cross)[0]["status"] == "applied"
        extra = [
            operation(book, "bill", expense(book, alice_asset), identifier=UUID(int=offset))
            for offset in range(2, 14)
        ]
        assert all(row["status"] == "applied" for row in push(postgres_engine, alice, extra))
        with Session(postgres_engine) as session:
            balances = [
                session.get(SyncEntity, asset).balance_minor for asset in (alice_asset, bob_asset)
            ]

        request_path = f"/api/v1/books/{book}/requests"
        requested = client.post(
            request_path, headers=headers(bob), json={"user_id": str(alice.principal.user_id)}
        )
        assert requested.status_code == 201, requested.text
        approved = client.post(
            f"{request_path}/{requested.json()['id']}/answer",
            headers=headers(carol),
            json={"approve": True},
        )
        assert approved.status_code == 204, approved.text
        assert (
            client.get(f"/api/v1/books/{book}/attributions", headers=headers(alice)).status_code
            == 403
        )
        with Session(postgres_engine) as session:
            departure = session.scalar(select(BookDeparture).where(BookDeparture.book_id == book))
            departure_id, target = departure.id, departure.target_book_id

        worker = Worker(postgres_engine, settings)
        try:
            assert worker.run_once()
        finally:
            worker.close()
        with Session(postgres_engine) as session:
            departure = session.get(BookDeparture, departure_id)
            assert departure.state == "running" and departure.bill_count == 11
            assert session.get(SyncEntity, source_id).scope_id == target
            assert session.get(SyncEntity, same_id).scope_id == target
            remaining = session.get(SyncEntity, cross_id)
            assert remaining.scope_id == book
            assert (
                remaining.payload["bill_type"] == "income" and not remaining.payload["allocations"]
            )

        run_departure(postgres_engine, settings, departure_id)
        path = f"/api/v1/books/{book}/departures/{departure_id}/bills"
        first = client.get(path, headers=headers(bob), params={"limit": 6}).json()
        second = client.get(path, headers=headers(bob), params={"after": first["next"]}).json()
        snapshots = {row["bill_id"]: row["data"] for row in first["items"] + second["items"]}
        assert len(snapshots) == 14
        assert snapshots[str(source_id)]["refund_source_minor"] == "100"
        assert snapshots[str(source_id)]["image_count"] == 1
        assert str(cross_id) not in snapshots

        with Session(postgres_engine) as session:
            updated = session.get(SyncEntity, source_id)
            [new_image] = updated.payload["attachment_ids"]
            assert new_image != image
            assert [
                session.get(SyncEntity, asset).balance_minor for asset in (alice_asset, bob_asset)
            ] == balances
        new_content = client.get(f"/api/v1/attachments/{new_image}/content", headers=headers(alice))
        assert new_content.status_code == 200 and new_content.content == old_image.content
        assert (
            client.get(f"/api/v1/attachments/{new_image}/content", headers=headers(bob)).status_code
            == 403
        )
