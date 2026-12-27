"""Favours between one user and their own persons: private, and never totalled."""

from uuid import UUID

from fastapi import APIRouter, Depends, Query, Request
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from flowtrace_server.admin.service import audit
from flowtrace_server.auth.dependencies import authenticated_request, get_session
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.service import assert_active_principal, now
from flowtrace_server.books.models import Book, BookMembership
from flowtrace_server.persistence.mutation import mutation_hash
from flowtrace_server.sync.common import (
    CommandRejected,
    checked_currency,
    run_transaction,
    visible_entity,
)
from flowtrace_server.sync.models import SyncEntity

from .models import Favor, Person, PersonState
from .schemas import FavorCreate, FavorInfo, FavorPage, FavorPatch, FavorResult, PersonMutation
from .service import private_change

MAX_FAVORS = 5000
router = APIRouter(prefix="/api/v1/favors", tags=["people"])


def favor_info(row):
    info = {
        "id": row.id,
        "revision": str(row.revision),
        "deleted": row.deleted,
        "person_id": row.person_id,
    }
    if row.deleted:
        return info
    return info | {
        "direction": row.direction,
        "what": row.what,
        "day": row.day,
        "amount": None
        if row.amount_minor is None
        else {
            "currency": row.currency,
            "currency_scale": row.currency_scale,
            "amount_minor": str(row.amount_minor),
        },
        "bill_id": row.bill_id,
    }


def _visible_links(session, actor, items):
    """A favour remains private to its author even if the linked bill moves away."""
    ids = {UUID(str(item["bill_id"])) for item in items if item.get("bill_id")}
    if not ids:
        return items
    visible = {
        str(identifier)
        for identifier in session.scalars(
            select(SyncEntity.id)
            .join(Book, Book.id == SyncEntity.scope_id)
            .join(BookMembership, BookMembership.book_id == Book.id)
            .where(
                SyncEntity.id.in_(ids),
                SyncEntity.entity_type == "bill",
                SyncEntity.deleted.is_(False),
                Book.deleted.is_(False),
                BookMembership.user_id == actor,
                BookMembership.active.is_(True),
            )
        )
    }
    return [
        item | {"bill_id": None}
        if item.get("bill_id") and str(item["bill_id"]) not in visible
        else item
        for item in items
    ]


def _set_amount(row, amount):
    if amount is None:
        row.amount_minor = row.currency = row.currency_scale = None
        return
    try:
        value = checked_currency(amount.model_dump())
    except CommandRejected as error:
        raise ApiError(error.code, error.status) from None
    row.amount_minor = value.minor
    row.currency, row.currency_scale = value.currency, value.currency_scale


def mutate_favor(session, principal, action, command, identifier):
    actor = principal.user_id

    def work(_, revision):
        row = session.get(Favor, identifier, populate_existing=True)
        if action == "create":
            if row is not None:
                raise ApiError("id_conflict", 409)
            person = session.get(Person, command.person_id, populate_existing=True)
            if person is None or person.user_id != actor:
                raise ApiError("not_found", 404)
            count = session.scalar(
                select(func.count())
                .select_from(Favor)
                .where(Favor.user_id == actor, Favor.deleted.is_(False))
            )
            if count >= MAX_FAVORS:
                raise ApiError("favor_limit", 409)
            row = Favor(
                id=identifier,
                user_id=actor,
                person_id=person.id,
                created_at=now(),
                deleted=False,
            )
        elif row is None or row.user_id != actor or row.deleted:
            raise ApiError("not_found", 404)
        if action == "delete":
            row.deleted, row.what, row.bill_id = True, "", None
            _set_amount(row, None)
        else:
            changes = command.model_fields_set
            for field in ("direction", "what", "day"):
                if field in changes:
                    setattr(row, field, getattr(command, field))
            if "amount" in changes:
                _set_amount(row, command.amount)
            if "bill_id" in changes:
                if command.bill_id is not None:
                    visible_entity(session, principal, command.bill_id, "bill")
                row.bill_id = command.bill_id
        row.revision = revision
        session.add(row)
        audit(session, actor, "favor." + action, identifier)
        session.flush()
        return FavorResult(
            operation_id=command.operation_id,
            revision=str(revision),
            favor=FavorInfo.model_validate(favor_info(row)),
        ).model_dump(mode="json")

    def project(result):
        [item] = _visible_links(session, actor, [result["favor"]])
        return result | {"favor": item}

    digest = mutation_hash("favor." + action, identifier, command)
    return private_change(session, principal, command, digest, work, project=project)


@router.get("", response_model=FavorPage)
def favors(
    request: Request,
    after: int = Query(0, ge=0, le=2**63 - 1),
    limit: int = Query(1000, ge=1, le=1000),
    session: Session = Depends(get_session),
):
    """Everything changed since ``after``, oldest change first."""
    principal = authenticated_request(session, request)

    def read():
        assert_active_principal(session, principal, lock=False)
        state = session.get(PersonState, principal.user_id)
        rows = list(
            session.scalars(
                select(Favor)
                .where(Favor.user_id == principal.user_id, Favor.revision > after)
                .order_by(Favor.revision, Favor.id)
                .limit(limit + 1)
            )
        )
        return {
            "revision": str(state.revision if state else 0),
            "items": _visible_links(
                session, principal.user_id, [favor_info(row) for row in rows[:limit]]
            ),
            "next": str(rows[limit - 1].revision) if len(rows) > limit else None,
        }

    return run_transaction(session, read, repeatable=True)


@router.post("", status_code=201, response_model=FavorResult)
def favor_create(body: FavorCreate, request: Request, session: Session = Depends(get_session)):
    return mutate_favor(session, authenticated_request(session, request), "create", body, body.id)


@router.patch("/{favor_id}", response_model=FavorResult)
def favor_patch(
    favor_id: UUID, body: FavorPatch, request: Request, session: Session = Depends(get_session)
):
    return mutate_favor(session, authenticated_request(session, request), "update", body, favor_id)


@router.delete("/{favor_id}", response_model=FavorResult)
def favor_delete(
    favor_id: UUID,
    body: PersonMutation,
    request: Request,
    session: Session = Depends(get_session),
):
    return mutate_favor(session, authenticated_request(session, request), "delete", body, favor_id)
