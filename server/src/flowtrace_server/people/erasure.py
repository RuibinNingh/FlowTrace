"""The background half of closing an account, in small steps that can be repeated.

Order matters: shared books are left first, their history is cleaned next, then
private books and finally everything else that was only this person's.
"""

from datetime import timedelta
from uuid import UUID

from sqlalchemy import delete, func, select, text, update

from flowtrace_server.admin.service import audit
from flowtrace_server.attachments.models import Attachment
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.models import User
from flowtrace_server.auth.service import PASSWORDS, now, secret
from flowtrace_server.books.departures import (
    changed_events,
    detach,
    finish_membership,
    start_departure,
)
from flowtrace_server.books.membership import active_members
from flowtrace_server.books.models import Book, BookMembership, SyncScope
from flowtrace_server.imports.staging_models import ImportPublicationChunk
from flowtrace_server.jobs.store import stamp
from flowtrace_server.sync.attribution import account_scopes
from flowtrace_server.sync.canonical import content_hash
from flowtrace_server.sync.common import lock_scopes, write_changes
from flowtrace_server.sync.models import LedgerEntry, SyncChange, SyncEntity

from .closing import (
    begin_close,
    cancelled_register,
    queue_grace,
    queue_step,
    register_closed,
    withdraw_request,
)
from .models import BookDeparture, Person, PersonLink
from .service import bump_persons

BILLS_PER_STEP = 1000
CHANGES_PER_STEP = 10000
PAIRS_PER_STEP = 40
PHASES = ("leave", "clean", "erase", "personal", "record")


def close_step(session, job, data_directory):
    payload = job.payload
    user = session.get(User, job.owner_user_id)
    if payload.get("phase") == "grace":
        if not user.close_request_id or payload.get("request") != str(user.close_request_id):
            return {"code": "close_request_obsolete"}
        if user.close_request_id in cancelled_register(data_directory):
            withdraw_request(session, user)
            return {"code": "close_withdrawn"}
        if stamp(session) < user.close_due_at:
            # Even an early manual retry cannot shorten the grace period.
            queue_grace(session, user)
            return {"code": "close_waiting"}
        begin_close(session, user)
        return {"code": "account_close_progress"}
    if (
        not {"run", "step", "phase"} <= set(payload) <= {"run", "step", "phase", "after", "waited"}
        or payload["phase"] not in PHASES
    ):
        raise ApiError("job_payload_invalid", 422)
    if not user.erasure_started:
        raise ApiError("job_payload_invalid", 422)
    following = _STEPS[payload["phase"]](session, user, payload, data_directory)
    if following is None:
        return {"code": "account_closed"}
    delay = following.pop("delay", 0)
    queue_step(
        session,
        user.id,
        {"run": payload["run"], "step": payload["step"] + 1, **following},
        available_at=now() + timedelta(seconds=delay) if delay else None,
    )
    return {"code": "account_close_progress"}


def _leave(session, user, payload, _):
    running = session.scalar(
        select(BookDeparture)
        .where(BookDeparture.state == "running", BookDeparture.user_id == user.id)
        .order_by(BookDeparture.id)
        .limit(1)
    )
    if running is not None:
        return _wait(payload)
    for book in session.scalars(
        select(Book)
        .join(BookMembership, BookMembership.book_id == Book.id)
        .where(BookMembership.user_id == user.id, BookMembership.active.is_(True))
        .order_by(Book.id)
    ).all():
        lock_scopes(session, {user.id, book.id})
        session.refresh(book)
        if len(active_members(session, book.id)) <= 1:
            continue
        other = session.scalar(
            select(BookDeparture)
            .where(BookDeparture.book_id == book.id, BookDeparture.state == "running")
            .limit(1)
        )
        if other is not None:
            return _wait(payload)
        member = session.get(BookMembership, (book.id, user.id))
        if book.deleted:
            finish_membership(session, book.id, member)
        else:
            start_departure(session, member, actor=user.id, mode="wipe", closing=True)
        return {"phase": "leave"}
    return {"phase": "clean"}


def _wait(payload):
    """A departure is still moving bills. Look again, less often the longer it takes."""
    waited = payload.get("waited", 0) + 1
    return {"phase": "leave", "waited": waited, "delay": min(2**waited, 600)}


def _doomed(session, user):
    """Books nobody else is in. They disappear with the account."""
    others = (
        select(BookMembership.book_id)
        .where(
            BookMembership.book_id == Book.id,
            BookMembership.user_id != user.id,
            BookMembership.active.is_(True),
        )
        .exists()
    )
    mine = (
        select(BookMembership.book_id)
        .where(
            BookMembership.book_id == Book.id,
            BookMembership.user_id == user.id,
            BookMembership.active.is_(True),
        )
        .exists()
    )
    return set(
        session.scalars(select(Book.id).where(~others, mine | (Book.owner_user_id == user.id)))
    )


def _clean(session, user, payload, _):
    doomed = _doomed(session, user)
    query = (
        select(BookMembership.book_id)
        .where(BookMembership.user_id == user.id, BookMembership.book_id.not_in(doomed))
        .order_by(BookMembership.book_id)
        .limit(1)
    )
    if payload.get("after"):
        query = query.where(BookMembership.book_id > UUID(payload["after"]))
    book_id = session.scalar(query)
    if book_id is None:
        return {"phase": "erase"}
    scopes = lock_scopes(session, {user.id, book_id})
    values = {"book": book_id, "user": user.id, "doomed": list(doomed)}
    # Bills that were theirs and are gone from this book: withdrawn just now or in
    # an earlier departure, or deleted at some point.
    gone = list(
        session.scalars(
            text(
                """
                SELECT e.id FROM sync_entities e JOIN books b ON b.id = e.scope_id
                WHERE e.scope_id = :book AND e.entity_type = 'bill' AND (e.deleted OR b.deleted)
                  AND (e.payer_user_id = :user
                       OR (e.payer_user_id IS NULL AND e.recorded_by_user_id = :user)
                       OR e.id IN (SELECT d.bill_id FROM departed_bills d
                                   JOIN book_departures p ON p.id = d.departure_id
                                   WHERE d.book_id = :book AND p.user_id = :user))
                """
            ),
            values,
        )
    )
    session.execute(delete(LedgerEntry).where(LedgerEntry.bill_id.in_(gone)))
    session.execute(
        update(SyncEntity)
        .where(SyncEntity.id.in_(gone))
        .values(
            deleted=True,
            payload=func.jsonb_build_object(
                "bill_type", SyncEntity.payload["bill_type"], "book_id", str(book_id)
            ),
            payer_kind=None,
            payer_user_id=None,
            payer_person_id=None,
        )
    )
    commits = set(
        session.scalars(
            text(
                """
                UPDATE sync_changes c SET deleted = true, data = NULL FROM sync_entities e
                WHERE c.scope_id = :book AND c.entity_type = 'bill' AND NOT c.deleted
                  AND e.id = c.entity_id AND (e.id = ANY(:gone) OR e.scope_id = ANY(:doomed))
                RETURNING c.commit_id
                """
            ),
            {**values, "gone": gone},
        )
    )
    _rehash_publications(session, commits)
    session.execute(
        text(
            """
            UPDATE ai_change_items SET before = NULL, label = '{"name": ""}'::jsonb
            WHERE entity_type = 'bill' AND scope_id = :book
              AND (entity_id = ANY(:gone)
                   OR entity_id IN (SELECT id FROM sync_entities WHERE scope_id = ANY(:doomed)))
            """
        ),
        {**values, "gone": gone},
    )
    session.execute(
        text(
            """
            UPDATE book_activities SET data = '{}'::jsonb
            WHERE book_id = :book AND kind LIKE 'bill.%'
              AND (entity_id = ANY(:gone)
                   OR entity_id IN (SELECT id FROM sync_entities WHERE scope_id = ANY(:doomed)))
            """
        ),
        {**values, "gone": gone},
    )
    session.execute(
        text(
            """
            UPDATE attachments a SET status = 'deleting' WHERE a.scope_id = :book
              AND a.created_by = :user AND a.status = 'ready' AND NOT EXISTS
                  (SELECT 1 FROM attachment_refs r WHERE r.attachment_id = a.id)
            """
        ),
        values,
    )
    # Names this person gave to people, in anyone's snapshots of this book.
    session.execute(
        text(
            """
            UPDATE departed_bills SET person_name = NULL
            WHERE book_id = :book AND person_name IS NOT NULL
              AND (data #>> '{payer,person_id}' IN
                       (SELECT id::text FROM persons WHERE user_id = :user)
                   OR departure_id IN (SELECT id FROM book_departures
                                       WHERE book_id = :book AND user_id = :user))
            """
        ),
        values,
    )
    session.get(BookMembership, (book_id, user.id), populate_existing=True).left_name = None
    session.get(Book, book_id, populate_existing=True).people_version += 1
    # Downloads prepared before this point may still hold the old text.
    scopes[book_id].permission_version += 1
    session.flush()
    _drop_prepared_downloads(session, [book_id], user.id)
    return {"phase": "clean", "after": str(book_id)}


def _rehash_publications(session, commits):
    """An import by someone else keeps its shape, with withdrawn bills blanked."""
    from flowtrace_server.sync.reader import _change_dict

    for piece in session.scalars(
        select(ImportPublicationChunk).where(ImportPublicationChunk.commit_id.in_(commits))
    ).all():
        rows = session.scalars(
            select(SyncChange)
            .where(SyncChange.commit_id == piece.commit_id)
            .order_by(SyncChange.scope_id, SyncChange.scope_revision, SyncChange.event_index)
            .execution_options(populate_existing=True)
        )
        piece.sha256 = content_hash([_change_dict(row) for row in rows])


def _drop_prepared_downloads(session, scope_ids, user_id):
    """Blank cached pages that cover these scopes, whoever asked for them."""
    values = {"scopes": [str(identifier) for identifier in scope_ids], "user": user_id}
    for page, parent, key in (
        ("sync_snapshot_pages", "sync_snapshots", "snapshot_id"),
        ("sync_pull_pages", "sync_pull_sessions", "pull_id"),
    ):
        session.execute(
            text(
                f"UPDATE {page} SET response = '{{}}'::jsonb FROM {parent} s "
                f"WHERE s.id = {page}.{key} "
                "AND (s.user_id = :user OR s.permission_versions ?| CAST(:scopes AS text[]))"
            ),
            values,
        )
    pulls = list(
        session.scalars(
            text(
                """
                SELECT s.id FROM group_pull_sessions s
                WHERE s.user_id = :user OR s.permission_versions ?| CAST(:scopes AS text[])
                   OR EXISTS (SELECT 1 FROM group_pull_units u WHERE u.pull_id = s.id
                              AND u.source_scope_id = ANY(CAST(:scopes AS uuid[])))
                   OR EXISTS (SELECT 1 FROM group_pull_units u
                              JOIN import_publications p ON p.id = u.publication_id
                              JOIN import_batches b ON b.id = p.batch_id
                              WHERE u.pull_id = s.id AND b.user_id = :user)
                FOR UPDATE OF s
                """
            ),
            values,
        )
    )
    for statement in (
        "DELETE FROM group_pull_pages WHERE pull_id = ANY(:pulls)",
        "DELETE FROM group_pull_units WHERE pull_id = ANY(:pulls)",
        # The same tombstone a device leaves when it discards a download itself.
        """
        UPDATE group_pull_sessions SET status = 'failed', build_state = '{"collected": true}',
            next_step_token_hash = NULL, manifest = NULL, manifest_sha256 = NULL,
            first_page_token = NULL, reserved_bytes = 0, page_count = 0, unit_count = 0,
            base_cursors = '{}', checkpoint = '{}', permission_versions = '{}'
        WHERE id = ANY(:pulls)
        """,
    ):
        session.execute(text(statement), {"pulls": pulls})


def _erase(session, user, payload, _):
    doomed = _doomed(session, user)
    if _cut_outside_links(session, user, doomed):
        return {"phase": "erase"}
    for book_id in sorted(doomed):
        lock_scopes(session, {user.id, book_id})
        book = session.get(Book, book_id, populate_existing=True)
        member = session.get(BookMembership, (book_id, user.id), populate_existing=True)
        if book.name == "" and (member is None or not member.active):
            continue
        if len([row for row in active_members(session, book_id) if row.user_id != user.id]):
            # Someone joined with a link that was already being used.
            return {"phase": "leave"}
        _erase_book_step(session, user, book)
        return {"phase": "erase"}
    return {"phase": "personal"}


def _cut_outside_links(session, user, doomed):
    """Refunds may point across books. Free the side that other people keep."""
    from flowtrace_server.sync.commands import _touch

    pairs = session.execute(
        text(
            """
            SELECT r.id AS receipt, s.id AS source, r.scope_id AS receipt_scope,
                   s.scope_id AS source_scope
            FROM sync_entities r
            CROSS JOIN LATERAL jsonb_array_elements(
                CASE WHEN jsonb_typeof(r.payload->'allocations') = 'array'
                     THEN r.payload->'allocations' ELSE '[]'::jsonb END) a
            JOIN sync_entities s ON s.id = (a->>'source_bill_id')::uuid
            WHERE r.entity_type = 'bill' AND NOT r.deleted AND NOT s.deleted
              AND (r.scope_id = ANY(:doomed) OR r.scope_id IN
                      (SELECT book_id FROM book_memberships WHERE user_id = :user))
              AND (r.scope_id = ANY(:doomed)) <> (s.scope_id = ANY(:doomed))
            ORDER BY r.id, s.id LIMIT :size
            """
        ),
        {"doomed": list(doomed), "user": user.id, "size": PAIRS_PER_STEP},
    ).all()
    if not pairs:
        return False
    wanted = {user.id}
    for pair in pairs:
        wanted |= {pair.receipt_scope, pair.source_scope}
        for identifier in (pair.receipt, pair.source):
            wanted |= {
                scope.id
                for scope in account_scopes(session, session.get(SyncEntity, identifier).payload)
            }
    scopes = lock_scopes(session, wanted)
    kept = {}
    for pair in pairs:
        receipt = session.get(SyncEntity, pair.receipt, populate_existing=True)
        source = session.get(SyncEntity, pair.source, populate_existing=True)
        if receipt.deleted or not detach(receipt, source):
            continue
        for bill in (receipt, source):
            if bill.scope_id not in doomed:
                kept[bill.id] = bill
        session.flush()
    for bill in kept.values():
        _touch(bill)
    session.flush()
    events = [event for bill in kept.values() for event in changed_events(session, bill)]
    if events:
        write_changes(session, scopes, events)
    return True


def _erase_book_step(session, user, book):
    bills = list(
        session.scalars(
            select(SyncEntity.id)
            .where(SyncEntity.scope_id == book.id, SyncEntity.entity_type == "bill")
            .limit(BILLS_PER_STEP)
        )
    )
    if bills:
        _delete_entities(session, user, bills)
        return
    _drop_prepared_downloads(session, [book.id], user.id)
    removed = session.execute(
        text(
            """
            DELETE FROM sync_changes WHERE (scope_id, scope_revision, event_index) IN (
                SELECT scope_id, scope_revision, event_index FROM sync_changes
                WHERE scope_id = :book LIMIT :size)
            """
        ),
        {"book": book.id, "size": CHANGES_PER_STEP},
    ).rowcount
    if removed == CHANGES_PER_STEP:
        return
    _delete_entities(
        session,
        user,
        list(session.scalars(select(SyncEntity.id).where(SyncEntity.scope_id == book.id))),
    )
    _release_attachments(session, book.id)
    values = {"book": book.id}
    for statement in (
        "DELETE FROM ai_change_items WHERE scope_id = :book",
        "DELETE FROM book_activities WHERE book_id = :book",
        "DELETE FROM book_departures WHERE book_id = :book",
        "DELETE FROM departed_bills WHERE book_id = :book",
        "DELETE FROM book_requests WHERE book_id = :book",
        "DELETE FROM book_invites WHERE book_id = :book",
        "UPDATE book_memberships SET left_name = NULL WHERE book_id = :book",
    ):
        session.execute(text(statement), values)
    # An empty row stays because finished jobs and deleted files still point at it.
    member = session.get(BookMembership, (book.id, user.id), populate_existing=True)
    if member is not None:
        member.active, member.left_at = False, member.left_at or now()
    book.deleted, book.shared, book.name = True, False, ""
    session.get(SyncScope, book.id).permission_version += 1
    session.get(SyncScope, user.id).permission_version += 1


def _delete_entities(session, user, identifiers):
    """Remove records for good. The money of anyone else must not move."""
    session.flush()
    values = {"ids": identifiers, "user": user.id}
    foreign = session.scalar(
        text(
            """
            SELECT count(*) FROM ledger_entries l
            JOIN sync_entities a ON a.id = l.account_id
            JOIN sync_scopes s ON s.id = a.scope_id
            WHERE l.bill_id = ANY(:ids) AND s.kind = 'user' AND s.owner_user_id <> :user
            """
        ),
        values,
    )
    if foreign:
        raise ApiError("account_close_foreign_money", 409)
    for statement in (
        "DELETE FROM ledger_entries WHERE bill_id = ANY(:ids)",
        "DELETE FROM attachment_refs WHERE bill_id = ANY(:ids)",
        "DELETE FROM import_items WHERE entity_id = ANY(:ids)",
        "DELETE FROM sync_entities WHERE id = ANY(:ids)",
    ):
        session.execute(text(statement), values)
    session.expire_all()


def _release_attachments(session, scope_id):
    """Picture files leave with the next cleanup instead of after the usual wait."""
    session.execute(
        update(Attachment)
        .where(Attachment.scope_id == scope_id, Attachment.status != "deleted")
        .values(status="deleting", orphaned_at=now())
    )


def _personal(session, user, payload, _):
    linked = list(
        session.scalars(select(Person.user_id).where(Person.linked_user_id == user.id).distinct())
    )
    lock_scopes(session, {user.id, *linked})
    for owner in sorted(linked):
        revision = bump_persons(session, owner)
        session.execute(
            update(Person)
            .where(Person.user_id == owner, Person.linked_user_id == user.id)
            .values(linked_user_id=None, revision=revision)
        )
    session.execute(delete(PersonLink).where(PersonLink.used_by == user.id))
    # Remembered answers of others spell out who their person was.
    session.execute(
        text(
            """
            UPDATE person_receipts SET result = jsonb_set(result, '{persons}', (
                SELECT jsonb_agg(CASE WHEN p->>'linked_user_id' = :number
                                      THEN p || '{"linked_user_id": null, "linked_name": null}'
                                      ELSE p END)
                FROM jsonb_array_elements(result->'persons') p))
            WHERE user_id <> :user AND result @> jsonb_build_object('persons',
                jsonb_build_array(jsonb_build_object('linked_user_id', CAST(:number AS text))))
            """
        ),
        {"user": user.id, "number": str(user.id)},
    )
    _drop_prepared_downloads(session, [user.id], user.id)
    values = {"user": user.id}
    for statement in _PERSONAL:
        session.execute(text(statement), values)
    accounts = list(
        session.scalars(
            text(
                """
                SELECT id FROM sync_entities e WHERE scope_id = :user AND NOT EXISTS
                    (SELECT 1 FROM ledger_entries l WHERE l.account_id = e.id)
                """
            ),
            values,
        )
    )
    _delete_entities(session, user, accounts)
    # A transfer into an account that a shared book owns stays with that book, so
    # its other end stays too, without a name or a balance of its own.
    session.execute(
        text(
            """
            UPDATE sync_entities e SET payload = jsonb_build_object(
                    'name', '', 'kind', e.payload->'kind', 'hidden', true,
                    'include_in_net_assets', false,
                    'opening', jsonb_set(e.payload->'opening', '{amount_minor}', '"0"')),
                balance_minor = (SELECT sum(l.amount_minor) FROM ledger_entries l
                                 WHERE l.account_id = e.id)
            WHERE e.scope_id = :user
            """
        ),
        values,
    )
    _release_attachments(session, user.id)
    session.get(SyncScope, user.id).permission_version += 1
    user.username, user.display_name = f"closed-{user.id.hex}", None
    user.password_hash, user.avatar_version = PASSWORDS.hash(secret()), None
    user.profile_version += 1
    return {"phase": "record"}


_STAGES = "(SELECT id FROM import_stages WHERE owner_user_id = :user)"
_PULLS = "(SELECT id FROM group_pull_sessions WHERE user_id = :user)"
_PUBLICATIONS = (
    "(SELECT p.id FROM import_publications p JOIN import_batches b ON b.id = p.batch_id "
    "WHERE b.user_id = :user)"
)
_PERSONAL = (
    """
    DELETE FROM attachment_holds WHERE kind = 'job' AND attachment_id IN
        (SELECT id FROM attachments WHERE scope_id = :user)
    """,
    f"DELETE FROM import_publication_chunks WHERE publication_id IN {_PUBLICATIONS}",
    f"DELETE FROM import_publications WHERE id IN {_PUBLICATIONS}",
    f"DELETE FROM import_stage_upload_chunks WHERE stage_id IN {_STAGES}",
    f"DELETE FROM import_stage_rows WHERE stage_id IN {_STAGES}",
    f"DELETE FROM import_stage_requirements WHERE stage_id IN {_STAGES}",
    # A stage and its release receipt refer to each other, so both go at once.
    """
    WITH released AS (DELETE FROM import_stage_source_releases WHERE owner_user_id = :user)
    DELETE FROM import_stages WHERE owner_user_id = :user
    """,
    "DELETE FROM import_items WHERE user_id = :user",
    "DELETE FROM import_batches WHERE user_id = :user",
    "DELETE FROM sync_changes WHERE scope_id = :user",
    "DELETE FROM sync_receipts WHERE user_id = :user",
    "DELETE FROM sync_pull_pages WHERE pull_id IN "
    "(SELECT id FROM sync_pull_sessions WHERE user_id = :user)",
    "DELETE FROM sync_pull_sessions WHERE user_id = :user",
    "DELETE FROM sync_snapshot_pages WHERE snapshot_id IN "
    "(SELECT id FROM sync_snapshots WHERE user_id = :user)",
    "DELETE FROM sync_snapshots WHERE user_id = :user",
    f"DELETE FROM group_pull_pages WHERE pull_id IN {_PULLS}",
    f"DELETE FROM group_pull_units WHERE pull_id IN {_PULLS}",
    "DELETE FROM group_pull_sessions WHERE user_id = :user",
    "DELETE FROM sync_clients WHERE user_id = :user",
    "DELETE FROM asset_config_receipts WHERE user_id = :user",
    "DELETE FROM asset_config_states WHERE user_id = :user",
    "DELETE FROM asset_groups WHERE user_id = :user",
    "DELETE FROM currency_preferences WHERE user_id = :user",
    "DELETE FROM valuation_rates WHERE user_id = :user",
    "DELETE FROM favors WHERE user_id = :user",
    "DELETE FROM person_receipts WHERE user_id = :user",
    "DELETE FROM person_state WHERE user_id = :user",
    # A person still named as the payer of a shared bill keeps an empty row.
    """
    DELETE FROM persons WHERE user_id = :user AND NOT EXISTS
        (SELECT 1 FROM sync_entities e WHERE e.payer_person_id = persons.id)
    """,
    "DELETE FROM person_links WHERE person_id IN (SELECT id FROM persons WHERE user_id = :user)",
    "UPDATE persons SET name = '', linked_user_id = NULL WHERE user_id = :user",
    "DELETE FROM ai_changes WHERE user_id = :user",
    "DELETE FROM ai_keys WHERE user_id = :user",
    "DELETE FROM refresh_tokens WHERE session_id IN "
    "(SELECT id FROM sessions WHERE user_id = :user)",
    "DELETE FROM sessions WHERE user_id = :user",
    "DELETE FROM user_avatars WHERE user_id = :user",
)


def _record(session, user, payload, data_directory):
    # Everything is already erased here. Should the server stop between the file
    # and the commit, this step simply runs again.
    register_closed(data_directory, user.id)
    user.enabled, user.closed_at = False, now()
    audit(session, user.id, "account.closed", user.id)
    return None


_STEPS = {
    "leave": _leave,
    "clean": _clean,
    "erase": _erase,
    "personal": _personal,
    "record": _record,
}
