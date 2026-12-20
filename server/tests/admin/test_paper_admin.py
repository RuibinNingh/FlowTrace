"""UI data boundaries and browser-only feedback, against isolated PostgreSQL."""

import re
from uuid import uuid4

import pytest
from sqlalchemy.orm import Session

from flowtrace_server.admin.queries import list_users
from flowtrace_server.admin.router import iso_time
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.models import User

from .conftest import ORIGIN, login
from .test_management import add_user

pytestmark = pytest.mark.postgres


def test_portal_limits_lists_and_keeps_invitation_tokens_out_of_history(admin_system):
    client, connection, _ = admin_system
    for index in range(5):
        add_user(connection, f"paper_{index}")
    csrf = login(client)
    codes = []
    for days in [1, 2, 7, 30]:
        issued = client.post(
            "/admin/invites", headers=ORIGIN, data={"days": days, "csrf_token": csrf}
        )
        assert issued.status_code == 200
        assert "no-store" in issued.headers["cache-control"]
        assert "private" in issued.headers["cache-control"]
        code = re.search(r'data-testid="invite-token">([^<]+)</code>', issued.text).group(1)
        assert code and issued.text.count(code) == 1
        codes.append(code)
    overview = client.get("/admin/overview").text
    assert overview.count('aria-label="查看登录设备"') == 5
    assert overview.count('data-state="可使用"') == 3
    assert "全部 6 个" in overview
    history = client.get("/admin/invites").text
    assert history.count('data-state="可使用"') == 4
    assert not any(code in history or code in overview for code in codes)
    with Session(connection, join_transaction_mode="create_savepoint") as session:
        for bad_limit in (0, 51):
            with pytest.raises(ApiError):
                list_users(session, page_size=bad_limit)


def test_recovery_portal_cannot_read_accounts_or_invites_from_home(admin_system):
    client, connection, _ = admin_system
    add_user(connection, "distinct_user")
    add_user(connection, "dedicated_recovery", ["recovery_admin"])
    csrf = login(client)
    client.post("/admin/invites", headers=ORIGIN, data={"days": 7, "csrf_token": csrf})
    login(client, "dedicated_recovery")
    html = client.get("/admin/overview").text
    assert "distinct_user" not in html and "admin_owner" not in html
    for marker in (
        "/admin/users",
        "/admin/invites",
        "/admin/configuration",
        "data-create",
        "data-state=",
    ):
        assert marker not in html
    assert "/admin/backups" in html
    assert client.get("/admin/invites").status_code == 403


def test_browser_owner_protection_and_bad_filters_are_actionable(admin_system):
    client, connection, owner = admin_system
    csrf = login(client)
    response = client.post(
        f"/admin/users/{owner}/enabled",
        headers={**ORIGIN, "accept": "text/html"},
        data={"csrf_token": csrf, "confirm_target": str(owner), "enabled": "false"},
    )
    assert response.status_code == 409
    assert "最后一个有效" in response.text
    assert 'name="confirm_target"' not in response.text
    with Session(connection, join_transaction_mode="create_savepoint") as session:
        assert session.get(User, owner).enabled
    page = client.get("/admin/audit", params={"actor": "wrong"}, headers={"accept": "text/html"})
    assert page.status_code == 422 and "完整的操作者编号" in page.text
    assert "/admin/audit/export" not in page.text
    assert iso_time("2026-10-27T08:00:00+08:00") == "2026-10-27 00:00 UTC"
    assert iso_time(str(uuid4())) == "时间未知"
