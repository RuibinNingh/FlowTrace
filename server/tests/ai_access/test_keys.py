"""Creating, listing, using and losing AI keys."""

from datetime import timedelta
from uuid import UUID, uuid4

import pytest
from sqlalchemy import select, update
from sqlalchemy.orm import Session
from test_identity import (  # noqa: F401
    ORIGIN,
    PASSWORD,
    bearer,
    identity,
    invite,
    login_admin,
    register_user,
)

from flowtrace_server.admin.models import AdminAudit
from flowtrace_server.ai_access import service
from flowtrace_server.ai_access.models import AiKey
from flowtrace_server.ai_access.permissions import ALL_PERMISSIONS
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.models import User, UserSession
from flowtrace_server.auth.service import digest, now
from flowtrace_server.books.models import Book

pytestmark = pytest.mark.postgres
URL = "/api/v1/ai-keys"
READ = {"name": "桌面助手", "permissions": ["bills.read"], "all_books": True}


class Case:
    def __init__(self, client, connection):
        self.client, self.connection = client, connection
        self.csrf = login_admin(client)
        self.tokens = register_user(client, invite(client, self.csrf))
        self.headers = bearer(self.tokens)
        self.user_id = UUID(self.tokens["user_id"])

    def db(self):
        return Session(self.connection, join_transaction_mode="create_savepoint")

    def create(self, headers=None, **changes):
        return self.client.post(URL, json={**READ, **changes}, headers=headers or self.headers)

    def created(self, **changes):
        response = self.create(**changes)
        assert response.status_code == 201, response.text
        return response.json()

    def authenticate(self, raw):
        with self.db() as session:
            result = service.authenticate_key(session, raw)
            session.commit()
            return result

    def rejected(self, raw):
        with pytest.raises(ApiError) as error:
            self.authenticate(raw)
        return error.value.code, error.value.status

    def book(self, user_id=None):
        with self.db() as session:
            return session.scalar(
                select(Book.id).where(Book.owner_user_id == (user_id or self.user_id))
            )


@pytest.fixture
def case(identity):  # noqa: F811
    client, connection, _ = identity
    return Case(client, connection)


def test_key_is_shown_once_and_only_its_hash_is_stored(case):
    made = case.created(days=30)
    raw, item = made["key"], made["item"]
    assert raw.startswith("ftk_") and len(raw) > 40
    assert item["hint"] == raw[-4:] and item["status"] == "active"
    assert item["last_used_at"] is None
    listed = case.client.get(URL, headers=case.headers)
    assert listed.json()["items"] == [item]
    assert raw not in listed.text
    with case.db() as session:
        record = session.get(UserSession, UUID(item["id"]))
        assert record.purpose == "mcp" and record.access_hash == digest(raw)
        assert timedelta(days=29) < record.expires_at - now() <= timedelta(days=30)
        assert record.access_expires_at == record.idle_expires_at == record.expires_at
        audit = session.scalar(select(AdminAudit).where(AdminAudit.action == "ai_key.create"))
        assert audit.target_id == record.id and audit.summary == {"permissions": 1}


def test_key_carries_exactly_its_limits(case):
    book = case.book()
    raw = case.created(
        permissions=["bills.write", "bills.read"], all_books=False, book_ids=[str(book)]
    )["key"]
    principal = case.authenticate(raw)
    grant = principal.grant
    assert principal.user_id == case.user_id and principal.purpose == "mcp"
    assert principal.roles == frozenset()
    assert grant.permissions == {"bills.read", "bills.write"} and grant.book_ids == {book}
    assert case.authenticate(case.created()["key"]).grant.book_ids is None


def test_use_time_is_recorded_at_most_once_a_minute(case):
    made = case.created()
    key_id = UUID(made["item"]["id"])

    def used():
        with case.db() as session:
            return session.get(AiKey, key_id).last_used_at

    case.authenticate(made["key"])
    first = used()
    assert first is not None
    case.authenticate(made["key"])
    assert used() == first


@pytest.mark.parametrize(
    ("changes", "status", "code"),
    [
        ({"all_books": False}, 422, "ai_key_books_invalid"),
        ({"book_ids": [str(uuid4())]}, 422, "ai_key_books_invalid"),
        ({"permissions": ["bills.write"]}, 422, "ai_key_permissions_invalid"),
        ({"permissions": ["bills.read", "delete"]}, 422, "ai_key_permissions_invalid"),
        (
            {"permissions": ["bills.read", "members.manage"]},
            422,
            "ai_key_permission_unavailable",
        ),
        ({"all_books": False, "book_ids": [str(uuid4())]}, 403, "scope_forbidden"),
        ({"permissions": ["admin"]}, 422, None),
        ({"days": 3650}, 422, None),
        ({"name": "  "}, 422, None),
        ({"name": "a\nb"}, 422, None),
    ],
)
def test_invalid_requests_create_nothing(case, changes, status, code):
    response = case.create(**changes)
    assert response.status_code == status, response.text
    if code:
        assert response.json()["error"]["code"] == code
    assert case.client.get(URL, headers=case.headers).json()["items"] == []


def test_full_access_needs_the_current_password(case, monkeypatch):
    monkeypatch.setattr(service, "AVAILABLE_PERMISSIONS", ALL_PERMISSIONS)
    everything = {"permissions": list(ALL_PERMISSIONS)}
    for password in ({}, {"password": "Wrong-password-2026"}):
        response = case.create(**everything, **password)
        assert response.status_code == 403
        assert response.json()["error"]["code"] == "reauthentication_failed"
    assert case.create(**everything, password=PASSWORD).status_code == 201
    # The same permissions in one book are not full access.
    limited = case.create(**everything, all_books=False, book_ids=[str(case.book())])
    assert limited.status_code == 201


def test_other_users_books_and_keys_stay_out_of_reach(case):
    other = register_user(case.client, invite(case.client, case.csrf), "bob")
    foreign = case.create(all_books=False, book_ids=[str(case.book(UUID(other["user_id"])))])
    missing = case.create(all_books=False, book_ids=[str(uuid4())])
    assert foreign.status_code == missing.status_code == 403
    assert foreign.json()["error"]["code"] == missing.json()["error"]["code"]
    made = case.created()
    url = f"{URL}/{made['item']['id']}"
    assert case.client.get(URL, headers=bearer(other)).json()["items"] == []
    assert case.client.delete(url, headers=bearer(other)).status_code == 404
    assert case.authenticate(made["key"])


def test_revoked_key_stops_immediately_and_stays_listed(case):
    made = case.created()
    url = f"{URL}/{made['item']['id']}"
    assert case.client.delete(url, headers=case.headers).status_code == 204
    assert case.client.delete(url, headers=case.headers).status_code == 204
    assert case.rejected(made["key"]) == ("session_invalid", 401)
    items = case.client.get(URL, headers=case.headers).json()["items"]
    assert [item["status"] for item in items] == ["revoked"]
    # An app session is not an AI key and cannot be ended through this route.
    app = f"{URL}/{case.tokens['session_id']}"
    assert case.client.delete(app, headers=case.headers).status_code == 404


def test_expired_key_and_unknown_or_app_tokens_are_rejected(case):
    made = case.created()
    past = now() - timedelta(seconds=1)
    with case.db() as session:
        session.execute(
            update(UserSession)
            .where(UserSession.id == UUID(made["item"]["id"]))
            .values(expires_at=past, access_expires_at=past, idle_expires_at=past)
        )
        session.commit()
    assert case.rejected(made["key"]) == ("session_invalid", 401)
    items = case.client.get(URL, headers=case.headers).json()["items"]
    assert items[0]["status"] == "expired"
    for raw in ("ftk_unknown", case.tokens["access_token"], "", "ftk_" + "a" * 500):
        assert case.rejected(raw) == ("authentication_required", 401)


@pytest.mark.parametrize("action", ["disable", "password"])
def test_disabling_the_user_or_resetting_the_password_ends_keys(case, action):
    raw = case.created()["key"]
    page = {"csrf_token": case.csrf, "confirm_target": str(case.user_id)}
    if action == "disable":
        response = case.client.post(
            f"/admin/users/{case.user_id}/enabled",
            data={**page, "enabled": "false"},
            headers=ORIGIN,
            follow_redirects=False,
        )
    else:
        response = case.client.post(
            f"/admin/users/{case.user_id}/password",
            data={
                **page,
                "current_password": PASSWORD,
                "new_password": PASSWORD + "-new",
                "repeat_password": PASSWORD + "-new",
            },
            headers=ORIGIN,
            follow_redirects=False,
        )
    assert response.status_code in {200, 303}, response.text
    with case.db() as session:
        changed = session.get(User, case.user_id)
        assert changed.enabled is (action != "disable")
    assert case.rejected(raw) == ("session_invalid", 401)


def test_active_keys_are_limited(case, monkeypatch):
    monkeypatch.setattr(service, "MAX_ACTIVE_KEYS", 1)
    made = case.created()
    assert case.create().json()["error"]["code"] == "ai_key_limit"
    case.client.delete(f"{URL}/{made['item']['id']}", headers=case.headers)
    assert case.create().status_code == 201


def test_a_key_cannot_manage_keys(case):
    headers = {"authorization": "Bearer " + case.created()["key"]}
    assert case.client.get(URL, headers=headers).status_code == 403
    assert case.create(headers=headers).status_code == 403


def test_admin_sees_an_ai_connection_without_its_limits(case):
    case.created()
    page = case.client.get(f"/admin/users/{case.user_id}/sessions")
    assert page.status_code == 200
    assert "AI 连接" in page.text and "bills.read" not in page.text
