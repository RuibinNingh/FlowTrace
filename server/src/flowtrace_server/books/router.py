from typing import Literal
from uuid import UUID

from fastapi import APIRouter, Depends, Request
from pydantic import Field, field_validator
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from flowtrace_server.api.schemas import StrictModel
from flowtrace_server.auth.dependencies import (
    authenticated_request,
    get_session,
)
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.models import User
from flowtrace_server.auth.service import (
    assert_active_principal,
    now,
)
from flowtrace_server.books.membership import (
    book_grant,
    create_invite,
    join_invite,
    lock_scope_set,
    update_membership,
)
from flowtrace_server.books.models import Book, BookMembership, SyncScope
from flowtrace_server.books.schemas import (
    BookCreated,
    BookInviteResult,
    BookJoined,
    BookList,
    MemberList,
)
from flowtrace_server.domain.money import DomainError
from flowtrace_server.domain.timezone_rules import instant_business_date

router = APIRouter(prefix="/api/v1/books", tags=["books"])


class BookInput(StrictModel):
    id: UUID
    name: str = Field(min_length=1, max_length=80)
    currency: str = Field(default="CNY", pattern="^[A-Z]{3}$")
    timezone: str = "Asia/Shanghai"
    month_start_day: int = Field(default=1, ge=1, le=31)

    @field_validator("name")
    @classmethod
    def valid_name(cls, value: str) -> str:
        if "\x00" in value:
            raise ValueError("text_invalid")
        return value

    @field_validator("timezone")
    @classmethod
    def valid_timezone(cls, value: str) -> str:
        try:
            instant_business_date("2000-01-01T12:00:00Z", value)
        except DomainError:
            raise ValueError("timezone_invalid") from None
        return value


class MemberInviteInput(StrictModel):
    role: Literal["editor", "viewer"] = "editor"
    days: int = Field(default=7, ge=1, le=30)


class JoinInput(StrictModel):
    token: str = Field(min_length=20, max_length=128)


class MemberRoleInput(StrictModel):
    role: Literal["editor", "viewer"]


@router.get("", response_model=BookList)
def list_books(request: Request, session: Session = Depends(get_session)):
    principal = authenticated_request(session, request)
    rows = session.execute(
        select(Book, BookMembership.role)
        .join(BookMembership, Book.id == BookMembership.book_id)
        .where(
            BookMembership.user_id == principal.user_id,
            BookMembership.active.is_(True),
            Book.deleted.is_(False),
        )
        .order_by(Book.created_at)
    ).all()
    return {
        "items": [
            {
                "id": str(book.id),
                "name": book.name,
                "role": role,
                "currency": book.currency,
                "timezone": book.timezone,
                "month_start_day": book.month_start_day,
                "shared": book.shared,
            }
            for book, role in rows
        ]
    }


@router.post("", status_code=201, response_model=BookCreated)
def create_book(body: BookInput, request: Request, session: Session = Depends(get_session)):
    principal = authenticated_request(session, request)
    assert_active_principal(session, principal)
    existing = session.get(Book, body.id)
    if existing:
        if (
            existing.deleted
            or existing.owner_user_id != principal.user_id
            or existing.name != body.name
            or existing.currency != body.currency
            or existing.timezone != body.timezone
            or existing.month_start_day != body.month_start_day
        ):
            raise ApiError("id_conflict", 409)
        return {"id": str(existing.id), "replayed": True}
    if session.get(SyncScope, body.id) is not None:
        raise ApiError("id_conflict", 409)
    book = Book(
        id=body.id,
        name=body.name,
        owner_user_id=principal.user_id,
        shared=False,
        currency=body.currency,
        timezone=body.timezone,
        month_start_day=body.month_start_day,
        created_at=now(),
    )
    try:
        with session.begin_nested():
            session.add(book)
            session.flush()
    except IntegrityError:
        raise ApiError("id_conflict", 409) from None
    session.add_all(
        [
            BookMembership(
                book_id=book.id,
                user_id=principal.user_id,
                role="owner",
                active=True,
                joined_at=book.created_at,
            ),
            SyncScope(
                id=book.id,
                kind="book",
                owner_user_id=principal.user_id,
                book_id=book.id,
                revision=0,
                permission_version=1,
            ),
        ]
    )
    lock_scope_set(session, [principal.user_id])
    session.get(SyncScope, principal.user_id).permission_version += 1
    session.flush()
    from flowtrace_server.sync.service import initialize_book_sync

    initialize_book_sync(session, book)
    session.commit()
    return {"id": str(book.id), "replayed": False}


@router.post("/join", response_model=BookJoined)
def join_book(body: JoinInput, request: Request, session: Session = Depends(get_session)):
    principal = authenticated_request(session, request)
    return join_invite(session, principal, body.token)


@router.post("/{book_id}/invites", status_code=201, response_model=BookInviteResult)
def invite_member(
    book_id: UUID,
    body: MemberInviteInput,
    request: Request,
    session: Session = Depends(get_session),
):
    principal = authenticated_request(session, request)
    token, record, waiting = create_invite(session, principal, book_id, body.role, body.days)
    session.commit()
    return {
        "id": str(record.id),
        "token": token,
        "expires_at": record.expires_at,
        "role": record.role,
        "waiting": waiting,
    }


@router.get("/{book_id}/members", response_model=MemberList)
def list_members(book_id: UUID, request: Request, session: Session = Depends(get_session)):
    principal = authenticated_request(session, request)
    book_grant(session, principal, book_id)
    rows = session.execute(
        select(BookMembership, User.username)
        .join(User, User.id == BookMembership.user_id)
        .where(BookMembership.book_id == book_id, BookMembership.active.is_(True))
    ).all()
    return {
        "items": [
            {"user_id": str(member.user_id), "username": username, "role": member.role}
            for member, username in rows
        ]
    }


@router.patch("/{book_id}/members/{user_id}", status_code=204)
def member_role(
    book_id: UUID,
    user_id: UUID,
    body: MemberRoleInput,
    request: Request,
    session: Session = Depends(get_session),
):
    principal = authenticated_request(session, request)
    update_membership(session, principal, book_id, user_id, body.role)
    session.commit()


@router.delete("/{book_id}/members/{user_id}", status_code=204)
def remove_member(
    book_id: UUID, user_id: UUID, request: Request, session: Session = Depends(get_session)
):
    principal = authenticated_request(session, request)
    update_membership(session, principal, book_id, user_id, None)
    session.commit()
