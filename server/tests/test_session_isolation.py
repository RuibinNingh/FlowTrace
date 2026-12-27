"""An AI key session must not work anywhere outside its own entry point."""

import inspect
import re
from uuid import UUID, uuid4

import pytest
from fastapi.routing import APIRoute
from sqlalchemy.orm import Session
from test_identity import ORIGIN, bearer, identity, invite, login_admin, register_user  # noqa: F401

from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.models import User
from flowtrace_server.auth.service import authenticate_access, digest, issue_session
from flowtrace_server.sync import notify

pytestmark = pytest.mark.postgres

# These never authenticate a bearer token.
PUBLIC = {
    "/api/v1/server-info",
    "/api/v1/auth/login",
    "/api/v1/auth/register",
    "/api/v1/auth/refresh",
}
# Reads through its own connection, so the uncommitted fixture is invisible to
# it over HTTP. Its session check has a separate test below.
OWN_CONNECTION = {"/api/v1/sync/notify"}
# Signs in with a password instead of a token. A complete request proves that
# it turns a key away, which an empty one would not reach.
COMPLETE = {
    "/api/v1/auth/cancel-close": {
        "username": "alice",
        "password": "Synthetic-password-2026-only",
        "close_request_id": str(uuid4()),
    }
}


@pytest.fixture
def key(identity):  # noqa: F811
    client, connection, _ = identity
    tokens = register_user(client, invite(client, login_admin(client)))
    client.cookies.clear()
    with Session(connection, join_transaction_mode="create_savepoint") as session:
        user = session.get(User, UUID(tokens["user_id"]))
        _, issued = issue_session(session, user, uuid4(), "合成 AI", "mcp")
        session.commit()
    return client, connection, tokens, issued


def routes(items):
    for item in items:
        if isinstance(item, APIRoute):
            yield item
        else:
            # Included routers are kept whole and expanded on first use.
            yield from routes(getattr(getattr(item, "original_router", item), "routes", []))


def test_every_ordinary_route_rejects_an_ai_key(key):
    client, _, _, issued = key
    checked, unreached = 0, []
    for path, operations in client.app.openapi()["paths"].items():
        if not path.startswith("/api/v1") or path in PUBLIC | OWN_CONNECTION:
            continue
        url = re.sub(r"\{[^}]+\}", str(uuid4()), path)
        for method in operations:
            response = client.request(
                method.upper(),
                url,
                headers={**bearer(issued), **ORIGIN},
                json=COMPLETE.get(path),
            )
            checked += 1
            if response.status_code == 422:  # The empty request stopped before authentication.
                unreached.append((method, path))
                continue
            assert response.status_code == 403, (method, path, response.text)
            assert response.json()["error"]["code"] == "session_purpose_invalid", (method, path)
    assert checked > 60
    handlers = {
        (method.lower(), route.path): inspect.getsource(route.endpoint)
        for route in routes(client.app.routes)
        for method in route.methods
    }
    for item in unreached:
        assert "authenticated_request" in handlers[item], item


def test_authentication_itself_rejects_the_key(key):
    # Every route above authenticates through this function, including the ones
    # whose request body was too incomplete to reach it.
    _, connection, tokens, issued = key
    with Session(connection, join_transaction_mode="create_savepoint") as session:
        assert authenticate_access(session, tokens["access_token"]).purpose == "api_native"
        for admin in (False, True):
            with pytest.raises(ApiError) as rejected:
                authenticate_access(session, issued["access_token"], admin=admin)
            assert rejected.value.code == "session_purpose_invalid"


def test_change_notifications_reject_the_key(key, monkeypatch):
    _, connection, tokens, issued = key
    app_key, ai_key = digest(tokens["access_token"]), digest(issued["access_token"])

    class Joined(Session):  # The fixture's transaction already chose its isolation level.
        def connection(self, **_):
            return super().connection()

    monkeypatch.setattr(notify, "Session", Joined)
    result = notify._batch(connection, {app_key, ai_key})
    assert result[ai_key] == ("session_purpose_invalid", 403)
    assert result[app_key][0] == UUID(tokens["session_id"])


def test_admin_pages_and_refresh_reject_the_key(key):
    client, _, _, issued = key
    client.cookies.set("flowtrace_admin_session", issued["access_token"])
    page = client.get("/admin/overview", follow_redirects=False)
    assert page.status_code == 403
    refreshed = client.post("/api/v1/auth/refresh", json={"refresh_token": issued["access_token"]})
    assert refreshed.status_code == 401


def test_device_list_shows_only_app_sessions(key):
    client, _, tokens, _ = key
    items = client.get("/api/v1/sessions", headers=bearer(tokens)).json()["items"]
    assert [item["id"] for item in items] == [tokens["session_id"]]
