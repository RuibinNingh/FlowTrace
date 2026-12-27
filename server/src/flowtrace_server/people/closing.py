"""Preview, request and withdraw closure before the irreversible worker starts."""

import os
from datetime import datetime, timedelta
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
from flowtrace_server.auth.router import require_origin
from flowtrace_server.auth.service import (
    DUMMY_HASH,
    PASSWORDS,
    assert_active_principal,
    now,
    roles_for,
)
from flowtrace_server.books.departures import departure_candidates
from flowtrace_server.books.membership import active_members
from flowtrace_server.books.models import Book, BookInvite, BookMembership
from flowtrace_server.jobs.models import BackgroundJob
from flowtrace_server.jobs.store import enqueue
from flowtrace_server.jobs.store import stamp as database_time
from flowtrace_server.profiles.service import verify_current_password
from flowtrace_server.sync.common import run_transaction
from flowtrace_server.sync.models import SyncEntity

from .models import Person, PersonLink

router = APIRouter(prefix="/api/v1", tags=["account-close"])
REGISTER_NAME = "closed-accounts.txt"
CANCELLED_NAME = "cancelled-closures.txt"
GRACE_DAYS = 30


class CloseBook(StrictModel):
    book_id: UUID
    name: str
    # Others go on using a shared book. A private one disappears.
    result: Literal["leave", "erase"]
    bill_count: int


class ClosePreview(StrictModel):
    grace_days: int
    books: list[CloseBook]
    account_count: int
    person_count: int
    blocked: Literal["last_admin_protected", "last_owner_protected"] | None


class CloseAccount(StrictModel):
    password: str = Field(min_length=1, max_length=256, repr=False)
    confirm_username: str = Field(min_length=1, max_length=64)


class ClosingStarted(StrictModel):
    state: Literal["pending"]
    close_request_id: UUID
    due_at: datetime


class CancelClose(StrictModel):
    username: str = Field(min_length=3, max_length=64, pattern=r"^[A-Za-z0-9][A-Za-z0-9_.-]*$")
    password: str = Field(min_length=12, max_length=256, repr=False)
    close_request_id: UUID


def _blocked(session, user_id):
    try:
        protect_management_identity(session, user_id, frozenset(), False)
    except ApiError as error:
        return error.code
    return None


@router.get("/users/me/close", response_model=ClosePreview)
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
            "grace_days": GRACE_DAYS,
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
    "/users/me/close",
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
    user.closing_at = database_time(session)
    user.close_due_at = user.closing_at + timedelta(days=GRACE_DAYS)
    user.close_request_id = uuid4()
    _revoke_sessions(session, user.id, user.closing_at)
    queue_grace(session, user)
    audit(session, user.id, "account.close_requested", user.id)
    session.commit()
    return {
        "state": "pending",
        "close_request_id": user.close_request_id,
        "due_at": user.close_due_at,
    }


def queue_grace(session, user):
    return queue_step(
        session,
        user.id,
        {"phase": "grace", "step": 0, "run": uuid4().hex, "request": str(user.close_request_id)},
        available_at=user.close_due_at,
    )


@router.post(
    "/auth/cancel-close",
    status_code=204,
    responses={
        401: {"model": ErrorResponse},
        409: {"model": ErrorResponse},
        429: {"model": ErrorResponse},
    },
)
def cancel_close(body: CancelClose, request: Request, session: Session = Depends(get_session)):
    # No access token survives a closure request. Require a fresh password and
    # the exact request, so replaying an old withdrawal cannot cancel a new one.
    if "authorization" in request.headers:
        raise ApiError("session_purpose_invalid", 403)
    if "origin" in request.headers:
        require_origin(request)
    user = session.scalar(
        select(User).where(User.username == body.username.lower()).with_for_update()
    )
    if user is None:
        PASSWORDS.verify(body.password, DUMMY_HASH)
        raise ApiError("invalid_credentials", 401)
    try:
        verify_current_password(user, body.password)
    except ApiError as error:
        if error.code == "password_incorrect":
            raise ApiError("invalid_credentials", 401) from None
        raise
    if (
        not user.enabled
        or user.close_request_id != body.close_request_id
        or database_time(session) >= user.close_due_at
    ):
        raise ApiError("close_request_invalid", 409)
    # A backup taken between application and withdrawal must never revive it.
    _register(request.app.state.settings.data_directory, CANCELLED_NAME, body.close_request_id)
    withdraw_request(session, user)
    session.commit()


def withdraw_request(session, user):
    session.execute(
        update(BackgroundJob)
        .where(
            BackgroundJob.owner_user_id == user.id,
            BackgroundJob.kind == "account_close",
            BackgroundJob.payload["request"].astext == str(user.close_request_id),
            BackgroundJob.status.in_(("pending", "retry_wait")),
        )
        .values(status="cancelled", error_code="close_withdrawn", updated_at=now())
    )
    user.closing_at = user.close_due_at = user.close_request_id = None
    audit(session, user.id, "account.close_withdrawn", user.id)


def _revoke_sessions(session, user_id, stamp):
    session.execute(
        update(UserSession)
        .where(UserSession.user_id == user_id, UserSession.revoked_at.is_(None))
        .values(revoked_at=stamp)
    )


def begin_close(session, user):
    """Start irreversible cleanup under the user lock after expiry or replay.

    Nobody can sign in from here on. The account stays enabled until the work is
    done because background work of a disabled account is cancelled.
    """
    stamp = now()
    if not user.erasure_started:
        user.closing_at = user.closing_at or stamp
        user.close_due_at = user.close_request_id = None
        user.profile_version += 1
        audit(session, user.id, "account.close_started", user.id)
    _revoke_sessions(session, user.id, stamp)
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
    return _read_register(data_directory, REGISTER_NAME)


def cancelled_register(data_directory: Path) -> list[UUID]:
    return _read_register(data_directory, CANCELLED_NAME)


def _read_register(data_directory, name):
    path = data_directory.absolute() / name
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
    _register(data_directory, REGISTER_NAME, user_id)


def _register(data_directory, name, identifier):
    if identifier in _read_register(data_directory, name):
        return
    path = data_directory.absolute() / name
    # Nothing else creates the folder on a server that never held a picture.
    path.parent.mkdir(parents=True, exist_ok=True)
    # The leading newline separates this entry from one cut short by a crash.
    descriptor = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
    with os.fdopen(descriptor, "a", encoding="ascii", newline="\n") as output:
        output.write(f"\n{identifier}\n")
        output.flush()
        os.fsync(output.fileno())
