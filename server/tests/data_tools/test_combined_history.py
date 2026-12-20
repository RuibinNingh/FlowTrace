"""Combined stage and standalone history is private and stable across devices."""

import hashlib
from uuid import uuid4

import pytest
from sync.helpers import actor, epoch, expense, revoke, share

from .test_import_transactions import request
from .test_staging_http import PREFIX, headers
from .test_staging_http import stage_http as stage_http

pytestmark = pytest.mark.postgres
BASE = "/api/v1/data-tools"


def test_combined_page_and_current_grants(stage_http, postgres_engine):
    client, engine = stage_http, postgres_engine
    owner, other = actor(engine), actor(engine)
    another = actor(engine, existing_user=owner.principal.user_id)
    share(engine, other, owner)

    def history(user=owner, **params):
        return client.get(BASE + "/import-history", headers=headers(user), params=params)

    assert history().json()["batches"] == []
    assert history(limit=101).status_code == 422
    assert history(cursor="no cursor").status_code == 422
    assert history(sync_epoch=str(uuid4())).status_code == 409
    original = request(engine, owner, [expense(owner.book_id)])
    assert (
        client.post(
            BASE + "/imports/apply", headers=headers(owner), json=original.model_dump()
        ).status_code
        == 200
    )
    body = {
        "stage_id": str(uuid4()),
        "client_id": str(owner.principal.client_id),
        "format": "qianji_csv",
        "sync_epoch": epoch(engine),
        "source_sha256": hashlib.sha256(b"csv").hexdigest(),
        "expected_bytes": 3,
        "mapping": {"template_mapping": {"scope_id": str(other.book_id), "timezone": "UTC"}},
    }
    for invalid in ["../name.csv", "c:\\data.csv", "a\nb", "  ", "..", "a" * 256]:
        assert (
            client.post(
                PREFIX, headers=headers(owner), json={**body, "file_name": invalid}
            ).status_code
            == 422
        )
    body["file_name"] = "午餐.csv"
    stage = client.post(PREFIX, headers=headers(owner), json=body)
    assert stage.status_code == 200, stage.text
    assert (
        client.post(
            PREFIX, headers=headers(owner), json={**body, "file_name": "other.csv"}
        ).status_code
        == 409
    )
    response = history(another, limit=1)
    assert response.status_code == 200 and "no-store" in response.headers["cache-control"]
    first = response.json()
    assert first["has_more"] and len(first["batches"]) == 1
    entry = first["batches"][0]
    assert entry["stage_id"] == body["stage_id"] and entry["file_name"] == "午餐.csv"
    assert entry["status"] == "uploading" and not entry["can_undo"]
    assert "mapping" not in response.text and "sha256" not in response.text
    second = history(another, cursor=first["next_cursor"], limit=1).json()
    assert not second["has_more"] and len(second["batches"]) == 1
    assert second["batches"][0]["batch_id"] == original.batch_id
    assert second["batches"][0]["can_undo"]
    assert history(other, batch_id=entry["batch_id"]).json()["batches"] == []
    revoke(engine, other, owner)
    assert history(another, batch_id=entry["batch_id"]).json()["batches"] == []
    assert len(history().json()["batches"]) == 1
