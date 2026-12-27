from uuid import UUID, uuid4

from alembic import command
from sqlalchemy import select, text
from sqlalchemy.orm import Session

from flowtrace_server.imports.schemas import ImportRequest, UndoRequest
from flowtrace_server.imports.service import apply_import, preview_undo, undo_import
from flowtrace_server.persistence.database import check_database, migration_config
from flowtrace_server.sync.models import SyncEntity
from tests.sync.helpers import account, actor, epoch, expense, operation, push, share


def migrate(connection, action, revision):
    config = migration_config()
    config.attributes["connection"] = connection
    getattr(command, action)(config, revision)
    return config.attributes.get("people_backfill")


def test_backfill_keeps_financial_content_and_frozen_events(postgres_engine):
    owner = actor(postgres_engine)
    asset = account(postgres_engine, owner)
    created = operation(owner.book_id, "bill", expense(owner.book_id, asset, amount="241"))
    assert push(postgres_engine, owner, created)[0]["status"] == "applied"
    bill_id = UUID(created["entity_id"])
    saved = text(
        "SELECT payload, revision, balance_minor FROM sync_entities "
        "WHERE id IN (:bill, :asset) ORDER BY id"
    )
    changes = text(
        "SELECT data FROM sync_changes WHERE entity_id = :bill ORDER BY scope_id, scope_revision"
    )
    keys = {"bill": bill_id, "asset": asset}
    with postgres_engine.begin() as connection:
        before = connection.execute(saved, keys).all()
        frozen = connection.execute(changes, {"bill": bill_id}).all()
        migrate(connection, "downgrade", "0021_ai_changes")
        assert connection.execute(saved, keys).all() == before
        counts = migrate(connection, "upgrade", "head")
        assert counts["recorded_from_push"] >= 1 and counts["payer_from_account"] >= 1
        assert all(type(count) is int and count >= 0 for count in counts.values())
        assert connection.execute(saved, keys).all() == before
        assert connection.execute(changes, {"bill": bill_id}).all() == frozen
    assert check_database(postgres_engine)
    with Session(postgres_engine) as session:
        row = session.scalar(select(SyncEntity).where(SyncEntity.id == bill_id))
        assert row.payer_user_id == owner.principal.user_id
        assert row.recorded_by_user_id == owner.principal.user_id
        assert row.payer_confirmed


def test_preupgrade_import_can_be_undone_and_reimported_with_attribution(postgres_engine):
    owner, colleague = actor(postgres_engine), actor(postgres_engine)
    share(postgres_engine, owner, colleague)
    common = {"client_id": str(owner.principal.client_id), "sync_epoch": epoch(postgres_engine)}
    imported = ImportRequest.model_validate(
        common
        | {
            "batch_id": str(uuid4()),
            "document": {
                "format": "flowtrace-data-v1",
                "source_namespace": "migration-" + uuid4().hex,
                "rows": [
                    {
                        "source_id": str(uuid4()),
                        "scope_id": str(owner.book_id),
                        "entity_type": "bill",
                        "payload": expense(owner.book_id),
                    }
                ],
            },
        }
    )
    with Session(postgres_engine) as session:
        result = apply_import(session, owner.principal, imported)
        [first] = result["created"]
        assert session.get(SyncEntity, UUID(first)).payer_kind is None

    with postgres_engine.begin() as connection:
        migrate(connection, "downgrade", "0021_ai_changes")
        counts = migrate(connection, "upgrade", "head")
        assert counts["recorded_from_import"] >= 1 and counts["payer_unknown"] >= 1
        assert counts["shared_books"] >= 1
    batch = UUID(imported.batch_id)
    with Session(postgres_engine) as session:
        row = session.get(SyncEntity, UUID(first))
        assert row.recorded_by_user_id == owner.principal.user_id
        assert row.payer_kind is None
        assert preview_undo(session, owner.principal, batch)["can_undo"]
        assert (
            undo_import(session, owner.principal, batch, UndoRequest(**common))["status"]
            == "undone"
        )
        assert session.get(SyncEntity, UUID(first)).deleted

    reimported = imported.model_copy(update={"batch_id": str(uuid4()), "paid_by_me": True})
    with Session(postgres_engine) as session:
        [second] = apply_import(session, owner.principal, reimported)["created"]
        row = session.get(SyncEntity, UUID(second))
        assert row.payer_user_id == owner.principal.user_id and row.payer_confirmed
        assert "payer" not in row.payload
