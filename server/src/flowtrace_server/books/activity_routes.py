from datetime import datetime
from uuid import UUID, uuid4, uuid5

from fastapi import APIRouter, Depends, Query, Request
from sqlalchemy import select
from sqlalchemy.orm import Session

from flowtrace_server.admin.service import audit
from flowtrace_server.api.schemas import StrictModel
from flowtrace_server.attachments.models import Attachment
from flowtrace_server.auth.dependencies import authenticated_request, get_session
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.service import assert_active_principal
from flowtrace_server.domain.money import DomainError
from flowtrace_server.people.models import BookActivity, DepartedBill, Person
from flowtrace_server.sync.attribution import (
    account_scopes,
    bill_members,
    payer_value,
    rights,
    set_payer,
)
from flowtrace_server.sync.commands import apply_command, scope_set
from flowtrace_server.sync.common import (
    CommandRejected,
    RetryScopeSet,
    lock_scopes,
    run_transaction,
    write_changes,
)
from flowtrace_server.sync.models import SyncEntity
from flowtrace_server.sync.projections import entity_event
from flowtrace_server.sync.schemas import Operation
from flowtrace_server.sync.writer import _lock_accounts

from .activities import describe_bill, record_if_shared
from .membership import book_grant
from .models import Book

router = APIRouter(prefix="/api/v1/books", tags=["book-activities"])
# These lean on other bills or on a balance at the time, so they are written anew instead.
NOT_RESTORABLE = {"refund", "reimbursement", "balance_adjustment"}


class ActivityItem(StrictModel):
    seq: int
    at: datetime
    actor_id: UUID | None
    kind: str
    entity_id: UUID | None
    data: dict
    can_restore: bool


class ActivityPage(StrictModel):
    items: list[ActivityItem]
    # Names of the people who appear as payers; members are named by /people.
    persons: dict[UUID, str]
    next: int | None


class RestoredBill(StrictModel):
    bill_id: UUID
    replayed: bool


def restored_id(bill_id):
    """The same deleted bill always comes back under the same number, so only once."""
    return uuid5(bill_id, "restored")


def _payers(data):
    yield data.get("payer")
    for change in data.get("changes", ()):
        if change["part"] == "payer":
            yield from (change["from"], change["to"])


def _restorable(session, principal, entity, members):
    return (
        entity is not None
        and entity.entity_type == "bill"
        and entity.deleted
        and "money" in entity.payload
        and entity.payload["bill_type"] not in NOT_RESTORABLE
        and rights(session, entity, members=members).permits(principal.user_id, "money")
        and session.get(SyncEntity, restored_id(entity.id)) is None
        and session.scalar(
            select(DepartedBill.id).where(
                DepartedBill.book_id == entity.scope_id, DepartedBill.bill_id == entity.id
            )
        )
        is None
    )


@router.get("/{book_id}/activities", response_model=ActivityPage)
def activities(
    book_id: UUID,
    request: Request,
    before: int | None = Query(None, ge=1),
    limit: int = Query(50, ge=1, le=100),
    session: Session = Depends(get_session),
):
    principal = authenticated_request(session, request)

    def read():
        assert_active_principal(session, principal, lock=False)
        book_grant(session, principal, book_id)
        query = select(BookActivity).where(BookActivity.book_id == book_id)
        if before is not None:
            query = query.where(BookActivity.seq < before)
        rows = list(session.scalars(query.order_by(BookActivity.seq.desc()).limit(limit + 1)))
        page, members = rows[:limit], bill_members(session, book_id)
        writable = any(row.kind == "bill.deleted" for row in page)
        if writable:
            try:
                book_grant(session, principal, book_id, write=True)
            except ApiError as error:
                if error.code not in {"scope_forbidden", "book_leaving"}:
                    raise
                writable = False
        persons = {
            UUID(payer["person_id"])
            for row in page
            for payer in _payers(row.data)
            if payer and payer["kind"] == "person"
        }
        return {
            "items": [
                {
                    "seq": row.seq,
                    "at": row.created_at,
                    "actor_id": row.actor_id,
                    "kind": row.kind,
                    "entity_id": row.entity_id,
                    "data": row.data,
                    "can_restore": writable
                    and row.kind == "bill.deleted"
                    and _restorable(
                        session, principal, session.get(SyncEntity, row.entity_id), members
                    ),
                }
                for row in page
            ],
            "persons": {
                identifier: name
                for identifier, name in session.execute(
                    select(Person.id, Person.name).where(
                        Person.id.in_(persons),
                        select(SyncEntity.id)
                        .where(
                            SyncEntity.scope_id == book_id,
                            SyncEntity.payer_person_id == Person.id,
                            SyncEntity.deleted.is_(False),
                        )
                        .exists(),
                    )
                )
                if name
            },
            "next": page[-1].seq if len(rows) > limit else None,
        }

    return run_transaction(session, read, repeatable=True)


def _command(session, principal, entity):
    """The old bill as a new command, without what is no longer there."""
    payload = {
        key: value for key, value in entity.payload.items() if key != "reimbursement_tracking"
    }
    if entity.payload.get("reimbursement_tracking"):
        payload["reimbursement_tracking"] = True

    def usable(identifier, kind):
        row = session.get(SyncEntity, UUID(identifier)) if identifier else None
        return (
            row is not None
            and not row.deleted
            and row.entity_type == kind
            and not row.payload.get("archived", False)
        )

    if not usable(payload.get("category_id"), "category"):
        payload["category_id"] = None
    payload["tag_ids"] = [tag for tag in payload.get("tag_ids", ()) if usable(tag, "tag")]
    if payload.get("fee") and not usable(payload["fee"].get("category_id"), "category"):
        payload["fee"] = {**payload["fee"], "category_id": None}
    if payload.get("account_id") and not usable(payload["account_id"], "account"):
        payload["account_id"] = None
    kept = []
    for identifier in payload.get("attachment_ids", ()):
        picture = session.get(Attachment, UUID(identifier))
        if picture and picture.status == "ready" and picture.scope_id == entity.scope_id:
            kept.append(identifier)
    payload["attachment_ids"] = kept
    return Operation.model_validate(
        {
            "operation_id": str(uuid4()),
            "entity_id": str(restored_id(entity.id)),
            "entity_type": "bill",
            "scope_id": str(entity.scope_id),
            "action": "create",
            "base_revision": "0",
            "depends_on": None,
            "payload": payload,
        }
    )


@router.post("/{book_id}/deleted-bills/{bill_id}/restore", response_model=RestoredBill)
def restore_bill(
    book_id: UUID, bill_id: UUID, request: Request, session: Session = Depends(get_session)
):
    principal = authenticated_request(session, request)

    def write():
        assert_active_principal(session, principal)
        book_grant(session, principal, book_id, write=True)
        entity = session.get(SyncEntity, bill_id)
        if entity is None or entity.scope_id != book_id or entity.entity_type != "bill":
            raise ApiError("not_found", 404)
        if not entity.deleted:
            raise ApiError("bill_not_deleted", 409)
        if "money" not in entity.payload:
            raise ApiError("restore_not_supported", 409)
        if entity.payload["bill_type"] in NOT_RESTORABLE:
            raise ApiError("restore_not_supported", 409)
        command = _command(session, principal, entity)
        scopes = lock_scopes(session, scope_set(session, principal, command) | {book_id})
        book_grant(session, principal, book_id, write=True)
        session.refresh(entity)
        members = bill_members(session, book_id)
        if not rights(session, entity, members=members).permits(principal.user_id, "money"):
            raise ApiError("bill_not_yours", 403)
        restored = session.get(SyncEntity, restored_id(bill_id), populate_existing=True)
        if restored is not None:
            if restored.deleted or restored.scope_id != book_id:
                raise ApiError("bill_already_restored", 409)
            return {"bill_id": restored.id, "replayed": True}
        if not _restorable(session, principal, entity, members):
            raise ApiError("restore_not_supported", 409)
        command = _command(session, principal, entity)
        if not scope_set(session, principal, command).issubset(scopes):
            raise RetryScopeSet
        _lock_accounts(session, principal, command, None, scopes)
        try:
            with session.begin_nested():
                row, events = apply_command(session, principal, command, None, scopes)
        except (CommandRejected, DomainError) as error:
            raise ApiError(error.code, getattr(error, "status", 422)) from None
        # It is the same expense of the same person, whoever brought it back.
        row.recorded_by_user_id = entity.recorded_by_user_id
        if not any(scope.kind == "user" for scope in account_scopes(session, row.payload)):
            set_payer(row, payer_value(entity), entity.payer_confirmed, entity.payer_set_at)
            row.payer_set_at = entity.payer_set_at
        session.flush()
        fresh = entity_event(session, row)
        events = [
            fresh
            if (event.scope_id, event.entity_id, event.entity_type)
            == (fresh.scope_id, fresh.entity_id, fresh.entity_type)
            else event
            for event in events
        ]
        write_changes(session, scopes, events)
        audit(session, principal.user_id, "bill.restored", row.id)
        record_if_shared(
            session,
            book_id,
            principal.user_id,
            "bill.restored",
            entity_id=row.id,
            data=describe_bill(session, row.payload, payer_value(row)),
        )
        if row.payer_person_id is not None:
            session.get(Book, book_id).people_version += 1
        return {"bill_id": row.id, "replayed": False}

    return run_transaction(session, write)
