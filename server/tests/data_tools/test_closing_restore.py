"""Replay the external closure register against an actual pre-closure dump."""

import os
from pathlib import Path
from shutil import copyfile
from uuid import UUID

import pytest
from people.test_closing import balance, clients, close, leftovers, work
from people.test_people import headers, invite
from sqlalchemy.orm import Session
from sync.helpers import account, actor, expense, operation, push

from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.models import User
from flowtrace_server.auth.service import verify_password
from flowtrace_server.backups.service import create_backup, restore_isolated
from flowtrace_server.people.closing import REGISTER_NAME
from flowtrace_server.persistence.database import build_engine, check_database
from flowtrace_server.tools.replay_closures import replay_closures

from .test_backup_restore import backup_engine as backup_engine
from .test_backup_restore import pg_binaries, settings_for


@pytest.mark.postgres
def test_replaying_a_dump_taken_before_closing(backup_engine, tmp_path: Path):
    source = settings_for(os.environ["FLOWTRACE_BACKUP_TEST_DATABASE_URL"], tmp_path / "source")
    target = settings_for(os.environ["FLOWTRACE_RESTORE_TEST_DATABASE_URL"], tmp_path / "restored")
    binaries = pg_binaries()
    owner, other = actor(backup_engine), actor(backup_engine)
    asset = account(backup_engine, other)
    client, settings = clients(backup_engine, source.data_directory)
    with client:
        invite(client, owner.book_id, owner, other)
        own = operation(owner.book_id, "bill", expense(owner.book_id, note="原快照备注"))
        kept = operation(owner.book_id, "bill", expense(owner.book_id, asset))
        assert push(backup_engine, owner, own)[0]["status"] == "applied"
        assert push(backup_engine, other, kept)[0]["status"] == "applied"
        before = balance(backup_engine, asset)
        me = client.get("/api/v1/users/me", headers=headers(owner)).json()
        packages = tmp_path / "packages"
        result = create_backup(source, packages, pg_dump=binaries / "pg_dump.exe")
        assert result["status"] == "verified"
        assert close(client, backup_engine, owner).status_code == 202
        work(backup_engine, settings, owner)

    report = restore_isolated(
        packages,
        UUID(result["backup_id"]),
        target,
        pg_restore=binaries / "pg_restore.exe",
        attachment_directory=target.data_directory / "attachments",
    )
    assert report["status"] == "isolated_verified"
    copyfile(source.data_directory / REGISTER_NAME, target.data_directory / REGISTER_NAME)
    restored = build_engine(target)
    try:
        check_database(restored)
        with Session(restored) as session:
            assert session.get(User, owner.principal.user_id).closed_at is None
        assert replay_closures(restored, target.data_directory) == 1
        assert replay_closures(restored, target.data_directory) == 0
        with Session(restored) as session, pytest.raises(ApiError):
            verify_password(session, me["username"], "Synthetic-password-2026-only")
        work(restored, target, owner)
        assert replay_closures(restored, target.data_directory) == 0
        assert leftovers(restored, me["username"]) == []
        assert balance(restored, asset) == before
        assert leftovers(restored, "原快照备注") == [("departed_bills", "原快照备注")]
    finally:
        restored.dispose()
