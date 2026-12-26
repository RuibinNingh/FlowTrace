"""Closing an account removes its imports and keeps other people's imports readable."""

from uuid import UUID, uuid4

import pytest
from people.test_closing import clients, close, leftovers, work
from sqlalchemy import select, text
from sqlalchemy.orm import Session
from sync.groups.test_group_service import create, pages
from sync.groups.test_group_service import ready as pull_ready
from sync.helpers import account, actor, expense, share

from flowtrace_server.imports.staging_models import ImportPublicationChunk

from .test_source_release import published, release
from .test_staging_parsers import source_file
from .test_staging_publish import apply, ready

pytestmark = pytest.mark.postgres


def bill_rows(book, asset, note, count=3):
    return [
        {
            "source_id": str(uuid4()),
            "entity_type": "bill",
            "scope_id": str(book),
            "payload": expense(book, asset, note=f"{note}{index}"),
        }
        for index in range(count)
    ]


def imported(engine, owner, book, note):
    asset = account(engine, owner)
    stage, _, _, lease = ready(
        engine, owner, source_file("flowtrace_json", bill_rows(book, asset, note))
    )
    apply(engine, lease)
    return UUID(stage.stage_id)


def test_own_imports_vanish_and_a_shared_import_is_blanked_in_place(postgres_engine, tmp_path):
    alice, bob = actor(postgres_engine), actor(postgres_engine)
    share(postgres_engine, alice, bob)
    book = alice.book_id
    # Her own import into the shared book, with the uploaded file already released.
    _, stage, body = published(postgres_engine, alice)
    release(postgres_engine, alice, stage, body)
    hers = imported(postgres_engine, alice, book, "秘密导入")
    his = imported(postgres_engine, bob, book, "阿宁导入")
    # One of the bills he imported had become hers by the time she leaves.
    with Session(postgres_engine) as session:
        taken = session.execute(
            text(
                """
                SELECT id FROM sync_entities WHERE scope_id = :book AND entity_type = 'bill'
                AND payload->>'note' = '阿宁导入1'
                """
            ),
            {"book": book},
        ).scalar_one()
        session.execute(
            text(
                """
                UPDATE sync_entities SET payer_kind = 'member', payer_user_id = :her,
                    payer_confirmed = true, payload = payload || '{"account_id": null}'
                WHERE id = :bill
                """
            ),
            {"her": alice.principal.user_id, "bill": taken},
        )
        session.execute(text("DELETE FROM ledger_entries WHERE bill_id = :bill"), {"bill": taken})
        session.commit()
        before = session.scalars(
            select(ImportPublicationChunk.sha256).where(
                ImportPublicationChunk.publication_id == his
            )
        ).all()
    # Bob is halfway through reading a history that contains her import.
    create(postgres_engine, bob)

    client, settings = clients(postgres_engine, tmp_path)
    with client:
        assert close(client, postgres_engine, alice).status_code == 202
        work(postgres_engine, settings, alice)

    with Session(postgres_engine) as session:
        for table, column in (
            ("import_stages", "owner_user_id"),
            ("import_stage_source_releases", "owner_user_id"),
            ("import_batches", "user_id"),
            ("import_items", "user_id"),
        ):
            assert (
                session.execute(
                    text(f"SELECT count(*) FROM {table} WHERE {column} = :her"),
                    {"her": alice.principal.user_id},
                ).scalar_one()
                == 0
            ), table
        assert session.get(ImportPublicationChunk, (hers, 0)) is None
        after = session.scalars(
            select(ImportPublicationChunk.sha256).where(
                ImportPublicationChunk.publication_id == his
            )
        ).all()
        assert len(after) == len(before) and after != before
        session.execute(text("DELETE FROM departed_bills"))
        session.commit()
    # What he uploaded himself is still his to read.
    assert leftovers(postgres_engine, "秘密") == []
    assert leftovers(postgres_engine, "阿宁导入1") == [("import_stage_rows", "阿宁导入1")]

    # A device that starts over still accepts the whole history of the book.
    _, pending = create(postgres_engine, bob)
    history = pages(postgres_engine, bob, pull_ready(postgres_engine, bob, pending))
    content = str(history)
    assert "阿宁导入0" in content and "阿宁导入1" not in content and str(taken) in content
