"""A key must be explicitly allowed to read its owner's private favours."""

from uuid import uuid4

from ai_helpers import bill, call, code, make_key, rpc, tools
from people.test_favors import favor, person
from people.test_people import headers
from sync.helpers import actor

from flowtrace_server.ai_access.permissions import ALL_PERMISSIONS


def test_private_favors_are_opt_in_paginated_and_read_only(client, postgres_engine):
    me, other = actor(postgres_engine), actor(postgres_engine)
    legacy, _ = make_key(postgres_engine, me, set(ALL_PERMISSIONS) - {"favors.read"})
    assert "list_favors" not in tools(client, legacy)
    assert code(call(client, legacy, "list_favors")) == "tool_unavailable"
    key, record = make_key(postgres_engine, me, ["bills.read", "favors.read"], books=[me.book_id])
    assert tools(client, key)["list_favors"]["annotations"]["readOnlyHint"]
    assert (
        code(call(client, key, "list_favors", user_id=str(other.principal.user_id)))
        == "arguments_invalid"
    )
    assert code(call(client, key, "list_favors", limit=101)) == "arguments_invalid"

    def add(who, name, **values):
        body = favor(person(client, who, name), **values)
        assert client.post("/api/v1/favors", headers=headers(who), json=body).status_code == 201
        return body["id"]

    add(other, "别人的人物")
    gone = add(me, "已删的")
    assert (
        client.request(
            "DELETE",
            f"/api/v1/favors/{gone}",
            headers=headers(me),
            json={"operation_id": str(uuid4())},
        ).status_code
        == 200
    )
    add(
        me,
        "妈妈",
        bill_id=bill(postgres_engine, me, note="账单私密备注"),
        amount={"currency": "CNY", "currency_scale": 2, "amount_minor": "6010"},
    )
    add(me, "朋友", direction="i_helped", what="帮忙搬家")
    page = call(client, key, "list_favors", limit=1)
    assert page["items"] == [
        {
            "person": "妈妈",
            "direction": "they_helped",
            "what": "帮忙照看猫三天",
            "day": "2026-10-06",
            "amount": {"amount": "60.10", "currency": "CNY"},
        }
    ]
    tail = call(client, key, "list_favors", after=page["next"])
    assert tail == {
        "items": [
            {
                "person": "朋友",
                "direction": "i_helped",
                "what": "帮忙搬家",
                "day": "2026-10-06",
                "amount": None,
            }
        ],
        "next": None,
    }
    assert (
        client.get("/api/v1/favors", headers={"Authorization": f"Bearer {key}"}).status_code == 403
    )
    assert client.delete(f"/api/v1/ai-keys/{record}", headers=headers(me)).status_code == 204
    assert rpc(client, key, "tools/list").status_code == 401
