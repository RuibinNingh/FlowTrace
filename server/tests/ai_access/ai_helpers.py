"""Requests and synthetic ledgers shared by the AI tool tests."""

import json

from sqlalchemy.orm import Session
from sync.helpers import expense, operation, push

from flowtrace_server.ai_access import service
from flowtrace_server.ai_access.schemas import AiKeyInput
from flowtrace_server.config import Settings
from flowtrace_server.main import create_app


def application(engine):
    app = create_app(Settings(_env_file=None, database_url=None, environment="test"))
    app.state.engine = engine
    return app


def make_key(engine, owner, permissions=("bills.read",), books=None):
    with Session(engine, expire_on_commit=False) as session:
        raw, _, record = service.create_key(
            session,
            owner.principal,
            AiKeyInput(
                name="合成 AI",
                permissions=list(permissions),
                all_books=books is None,
                book_ids=books or [],
                password="Synthetic-password-2026-only",
            ),
        )
        session.commit()
        return raw, record.id


def rpc(client, key, method, params=None, **headers):
    return client.post(
        "/mcp",
        # Escaped like many real clients do, which can also carry broken text.
        content=json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params or {}}),
        headers={
            "content-type": "application/json",
            "authorization": f"Bearer {key}",
            "accept": "application/json, text/event-stream",
            **headers,
        },
    )


def tools(client, key):
    response = rpc(client, key, "tools/list")
    assert response.status_code == 200, response.text
    return {tool["name"]: tool for tool in response.json()["result"]["tools"]}


def call(client, key, name, /, **arguments):
    response = rpc(client, key, "tools/call", {"name": name, "arguments": arguments})
    assert response.status_code == 200, response.text
    result = response.json()["result"]
    assert json.loads(result["content"][0]["text"]) == result["structuredContent"]
    return result["structuredContent"]


def code(value):
    return value["error"]["code"]


def applied(engine, owner, kind, payload, scope=None):
    command = operation(scope or owner.book_id, kind, payload)
    result = push(engine, owner, command)[0]
    assert result["status"] == "applied", result
    return command["entity_id"]


def category(engine, owner, name, parent=None):
    return applied(
        engine,
        owner,
        "category",
        {
            "name": name,
            "kind": "expense",
            "parent_id": parent,
            "icon": "food",
            "sort_order": 0,
        },
    )


def tag(engine, owner, name):
    return applied(engine, owner, "tag", {"name": name, "color": "#2279D7"})


def bill(engine, owner, **changes):
    return applied(engine, owner, "bill", expense(owner.book_id, **changes))
