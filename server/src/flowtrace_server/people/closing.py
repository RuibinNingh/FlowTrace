"""Closing one's own account: what will happen, and the point of no return."""

import os
from pathlib import Path
from typing import Literal
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, Request
from pydantic import Field
from sqlalchemy import delete, func, select, update
from sqlalchemy.orm import Session

from flowtrace_server.admin.service import (
    audit,
    lock_admin_control,
    protect_management_identity,
)
from flowtrace_server.api.schemas import ErrorResponse, StrictModel
from flowtrace_server.auth.dependencies import authenticated_request, get_session
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.models import AdminRole, Invite, User, UserSession
from flowtrace_server.auth.service import assert_active_principal, now, roles_for
from flowtrace_server.books.departures import departure_candidates
from flowtrace_server.books.membership import active_members
from flowtrace_server.books.models import Book, BookInvite, BookMembership
from flowtrace_server.jobs.store import enqueue
from flowtrace_server.profiles.service import verify_current_password
from flowtrace_server.sync.common import run_transaction
from flowtrace_server.sync.models import SyncEntity

from .models import Person, PersonLink

router = APIRouter(prefix="/api/v1/users", tags=["account-close"])
REGISTER_NAME = "closed-accounts.txt"


class CloseBook(StrictModel):
    book_id: UUID
    name: str
    # Others go on using a shared book. A private one disappears.
    result: Literal["leave", "erase"]
    bill_count: int


class ClosePreview(StrictModel):
    books: list[CloseBook]
    account_count: int
    person_count: int
    blocked: Literal["last_admin_protected", "last_owner_protected"] | None


class CloseAccount(StrictModel):
    password: str = Field(min_length=1, max_length=256, repr=False)
    confirm_username: str = Field(min_length=1, max_length=64)


class ClosingStarted(StrictModel):
    state: Literal["closing"]


def _blocked(session, user_id):
    try:
        protect_management_identity(session, user_id, frozenset(), False)
    except ApiError as error:
        return error.code
    return None


@router.get("/me/close", response_model=ClosePreview)
def close_preview(request: Request, session: Session = Depends(get_session)):
    principal = authenticated_request(session, request)

    def read():
        assert_active_principal(session, principal, lock=False)
        actor, books = principal.user_id, []
        for member, book in session.execute(
            select(BookMembership, Book)
            .join(Book, Book.id == BookMembership.book_id)
            .where(
                BookMembership.user_id == actor,
                BookMembership.active.is_(True),
                Book.deleted.is_(False),
            )
            .order_by(Book.created_at, Book.id)
        ).all():
            shared = len(active_members(session, book.id)) > 1
            books.append(
                {
                    "book_id": book.id,
                    "name": book.name,
                    "result": "leave" if shared else "erase",
                    "bill_count": sum(1 for _ in departure_candidates(session, member))
                    if shared
                    else _count(session, SyncEntity.scope_id == book.id, kind="bill"),
                }
            )
        return {
            "books": books,
            "account_count": _count(session, SyncEntity.scope_id == actor, kind="account"),
            "person_count": session.scalar(
                select(func.count()).select_from(Person).where(Person.user_id == actor)
            ),
            "blocked": _blocked(session, actor),
        }

    return run_transaction(session, read, repeatable=True)


def _count(session, scope, *, kind):
    return session.scalar(
        select(func.count())
        .select_from(SyncEntity)
        .where(scope, SyncEntity.entity_type == kind, SyncEntity.deleted.is_(False))
    )


@router.post(
    "/me/close",
    status_code=202,
    response_model=ClosingStarted,
    responses={429: {"model": ErrorResponse}},
)
def close_account(body: CloseAccount, request: Request, session: Session = Depends(get_session)):
    principal = authenticated_request(session, request)
    lock_admin_control(session)
    assert_active_principal(session, principal)
    user = session.get(User, principal.user_id)
    if body.confirm_username.strip().lower() != user.username.lower():
        raise ApiError("close_name_mismatch", 422)
    verify_current_password(user, body.password)
    protect_management_identity(session, user.id, frozenset(), False)
    begin_close(session, user)
    session.commit()
    return {"state": "closing"}


def begin_close(session, user):
    """The caller holds admin control and the user row, and has checked the password.

    Nobody can sign in from here on. The account stays enabled until the work is
    done because background work of a disabled account is cancelled.
    """
    stamp = now()
    if user.closing_at is None:
        user.closing_at = stamp
        user.profile_version += 1
        audit(session, user.id, "account.close_started", user.id)
    session.execute(
        update(UserSession)
        .where(UserSession.user_id == user.id, UserSession.revoked_at.is_(None))
        .values(revoked_at=stamp)
    )
    if roles_for(session, user.id):
        session.execute(delete(AdminRole).where(AdminRole.user_id == user.id))
    for issued in (Invite, BookInvite):
        session.execute(
            update(issued)
            .where(
                issued.created_by == user.id,
                issued.consumed_by.is_(None),
                issued.revoked_at.is_(None),
            )
            .values(revoked_at=stamp)
        )
    session.execute(
        update(PersonLink)
        .where(
            PersonLink.person_id.in_(select(Person.id).where(Person.user_id == user.id)),
            PersonLink.revoked_at.is_(None),
        )
        .values(revoked_at=stamp)
    )
    session.flush()
    return queue_step(session, user.id, {"run": uuid4().hex, "step": 0, "phase": "leave"})


def queue_step(session, user_id, payload, *, available_at=None):
    return enqueue(
        session,
        kind="account_close",
        occurrence_key=f"{user_id}:{payload['run']}:{payload['step']}",
        owner_user_id=user_id,
        payload=payload,
        available_at=available_at,
    )


def closed_register(data_directory: Path) -> list[UUID]:
    """Numbers of closed accounts, kept beside the database for restored backups."""
    path = data_directory.absolute() / REGISTER_NAME
    if not path.exists():
        return []
    numbers = []
    for line in path.read_text(encoding="ascii").split():
        try:
            numbers.append(UUID(line))
        except ValueError:
            continue  # Cut short by a crash; the unfinished step writes it again.
    return numbers


def register_closed(data_directory: Path, user_id: UUID):
    if user_id in closed_register(data_directory):
        return
    path = data_directory.absolute() / REGISTER_NAME
    # Nothing else creates the folder on a server that never held a picture.
    path.parent.mkdir(parents=True, exist_ok=True)
    # The leading newline separates this entry from one cut short by a crash.
    descriptor = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
    with os.fdopen(descriptor, "a", encoding="ascii", newline="\n") as output:
        output.write(f"\n{user_id}\n")
        output.flush()
        os.fsync(output.fileno())
