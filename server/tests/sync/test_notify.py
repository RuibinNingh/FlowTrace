from concurrent.futures import ThreadPoolExecutor
from time import monotonic, sleep
from uuid import uuid4

import pytest
from sqlalchemy.orm import Session

from flowtrace_server.auth.models import UserSession
from flowtrace_server.auth.service import now

from .helpers import actor, epoch, expense, operation, push, revoke, share

pytestmark = pytest.mark.postgres
PATH = "/api/v1/sync/notify"


def get(client, who, **params):
    return client.get(PATH, headers={"Authorization": "Bearer " + who.token}, params=params)


def wait_for_request(client, who):
    start = monotonic()
    while who.principal.session_id not in client.app.state.sync_waiters:
        assert monotonic() - start < 2
        sleep(0.01)


def test_notify_visibility_timeout_and_revocation(sync_http, postgres_engine, actors):
    owner, viewer, unrelated = actors
    share(postgres_engine, owner, viewer, "viewer")
    value = get(sync_http, viewer).json()
    assert set(value) == {"changed", "token"} and value["changed"] is False
    push(
        postgres_engine, unrelated, operation(unrelated.book_id, "bill", expense(unrelated.book_id))
    )
    start = monotonic()
    assert get(sync_http, viewer, after=value["token"], timeout=1).json() == value
    assert 0.95 <= monotonic() - start < 2
    with ThreadPoolExecutor() as pool:
        pending = pool.submit(get, sync_http, viewer, after=value["token"], timeout=5)
        wait_for_request(sync_http, viewer)
        start = monotonic()
        assert get(sync_http, viewer, after=value["token"], timeout=3).json() == value
        assert monotonic() - start < 1
        push(postgres_engine, owner, operation(owner.book_id, "bill", expense(owner.book_id)))
        changed = pending.result(timeout=2).json()
        assert changed["changed"] and value["token"] != changed["token"]
    assert not sync_http.app.state.sync_waiters
    revoke(postgres_engine, owner, viewer)
    removed = get(sync_http, viewer, after=changed["token"], timeout=0).json()
    assert removed["changed"]
    push(postgres_engine, owner, operation(owner.book_id, "bill", expense(owner.book_id)))
    assert not get(sync_http, viewer, after=removed["token"], timeout=0).json()["changed"]


def test_second_client_and_expired_session(sync_http, postgres_engine, actors):
    owner, _, _ = actors
    device = actor(postgres_engine, existing_user=owner.principal.user_id)
    before = get(sync_http, device, sync_epoch=epoch(postgres_engine)).json()
    with ThreadPoolExecutor() as pool:
        pending = pool.submit(get, sync_http, device, after=before["token"], timeout=5)
        wait_for_request(sync_http, device)
        push(postgres_engine, owner, operation(owner.book_id, "bill", expense(owner.book_id)))
        changed = pending.result(timeout=2).json()
        assert changed["changed"]
        pending = pool.submit(get, sync_http, device, after=changed["token"], timeout=5)
        wait_for_request(sync_http, device)
        with Session(postgres_engine) as session:
            session.get(UserSession, device.principal.session_id).revoked_at = now()
            session.commit()
        assert pending.result(timeout=2).status_code == 401
    assert not sync_http.app.state.sync_waiters


def test_notify_contract(sync_http, actors):
    owner, _, _ = actors
    assert "sync-notify-v1" in sync_http.get("/api/v1/server-info").json()["capabilities"]
    assert sync_http.get(PATH).status_code == 401
    stale = get(sync_http, owner, sync_epoch=str(uuid4()))
    assert stale.status_code == 409 and stale.json()["error"]["code"] == "epoch_changed"
    for params in ({"timeout": -1}, {"timeout": 31}, {"after": "bad"}, {"scope": "private"}):
        assert get(sync_http, owner, **params).status_code == 422
