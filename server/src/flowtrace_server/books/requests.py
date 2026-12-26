"""Application-session endpoints for second-member approval."""

from base64 import b64encode
from datetime import datetime
from uuid import UUID

from fastapi import APIRouter, Depends, Request
from sqlalchemy import select
from sqlalchemy.orm import Session

from flowtrace_server.admin.service import audit
from flowtrace_server.api.schemas import StrictModel
from flowtrace_server.auth.dependencies import authenticated_request, get_session
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.models import User
from flowtrace_server.auth.service import assert_active_principal, now
from flowtrace_server.people.models import BookRequest, UserAvatar
from flowtrace_server.people.schemas import BookRequestInfo
from flowtrace_server.sync.common import run_transaction

from .membership import (
    active_members,
    book_grant,
    check_invite,
    close_request,
    live_invites,
    lock_scope_set,
    lookup_invite,
    request_for_book,
    request_removal,
)
from .models import Book, BookInvite, BookMembership
from .router import JoinInput

router = APIRouter(prefix="/api/v1/books", tags=["book-requests"])


class InviteInfo(StrictModel):
    id: UUID
    created_by: UUID
    created_at: datetime | None
    expires_at: datetime
    waiting: bool


class InviteList(StrictModel):
    items: list[InviteInfo]


class InvitePreview(StrictModel):
    book_id: UUID
    book_name: str
    inviter_name: str
    inviter_avatar: str | None
    expires_at: datetime
    waiting: bool
    already_member: bool


class RemovalRequest(StrictModel):
    user_id: UUID


class RequestAnswer(StrictModel):
    approve: bool


@router.get("/{book_id}/invites", response_model=InviteList)
def list_invites(book_id: UUID, request: Request, session: Session = Depends(get_session)):
    principal = authenticated_request(session, request)

    def read():
        assert_active_principal(session, principal, lock=False)
        book_grant(session, principal, book_id)
        active = {member.user_id for member in active_members(session, book_id)}
        return {
            "items": [
                {
                    "id": row.id,
                    "created_by": row.created_by,
                    "created_at": row.created_at,
                    "expires_at": row.expires_at,
                    "waiting": len(active) > 1 and row.approved_by is None,
                }
                for row in session.scalars(
                    live_invites(book_id)
                    .where(BookInvite.created_by.in_(active))
                    .order_by(BookInvite.expires_at, BookInvite.id)
                )
            ]
        }

    return run_transaction(session, read, repeatable=True)


@router.delete("/{book_id}/invites/{invite_id}", status_code=204)
def revoke_invite(
    book_id: UUID,
    invite_id: UUID,
    request: Request,
    session: Session = Depends(get_session),
):
    principal = authenticated_request(session, request)
    assert_active_principal(session, principal)
    book_grant(session, principal, book_id, write=True, lock=True)
    invite = session.get(BookInvite, invite_id)
    if invite is None or invite.book_id != book_id:
        raise ApiError("not_found", 404)
    if invite.revoked_at is None and invite.consumed_by is None:
        approval = session.scalar(
            select(BookRequest).where(
                BookRequest.invite_id == invite_id, BookRequest.state == "open"
            )
        )
        if approval is not None:
            close_request(session, approval, principal.user_id, "cancelled")
        else:
            invite.revoked_at = now()
            session.get(Book, book_id).people_version += 1
        audit(session, principal.user_id, "book.invite_revoked", book_id)
    session.commit()


@router.post("/invites/preview", response_model=InvitePreview)
def preview_invite(body: JoinInput, request: Request, session: Session = Depends(get_session)):
    principal = authenticated_request(session, request)

    def read():
        assert_active_principal(session, principal, lock=False)
        invitation = lookup_invite(session, body.token)
        check_invite(session, invitation)
        book = session.get(Book, invitation.book_id)
        inviter = session.get(User, invitation.created_by)
        avatar = session.get(UserAvatar, inviter.id)
        members = {member.user_id for member in active_members(session, book.id)}
        return {
            "book_id": book.id,
            "book_name": book.name,
            "inviter_name": inviter.display_name or inviter.username,
            "inviter_avatar": b64encode(avatar.content).decode("ascii") if avatar else None,
            "expires_at": invitation.expires_at,
            "already_member": principal.user_id in members,
            "waiting": len(members) > 1 and invitation.approved_by is None,
        }

    return run_transaction(session, read, repeatable=True)


@router.post("/{book_id}/requests", status_code=201, response_model=BookRequestInfo)
def create_removal(
    book_id: UUID,
    body: RemovalRequest,
    request: Request,
    session: Session = Depends(get_session),
):
    principal = authenticated_request(session, request)
    record = request_removal(session, principal, book_id, body.user_id)
    result = {
        key: getattr(record, key)
        for key in ("id", "kind", "subject_user_id", "created_by", "expires_at")
    }
    session.commit()
    return result


@router.post("/{book_id}/requests/{request_id}/answer", status_code=204)
def answer_request(
    book_id: UUID,
    request_id: UUID,
    body: RequestAnswer,
    request: Request,
    session: Session = Depends(get_session),
):
    principal = authenticated_request(session, request)
    assert_active_principal(session, principal)
    book_grant(session, principal, book_id)
    record = request_for_book(session, book_id, request_id)
    scope_ids = {book_id}
    if record.subject_user_id is not None:
        scope_ids.add(record.subject_user_id)
    lock_scope_set(session, scope_ids)
    book_grant(session, principal, book_id)
    record = request_for_book(session, book_id, request_id)
    if principal.user_id in {record.created_by, record.subject_user_id}:
        raise ApiError("request_approver_required", 403)
    if body.approve and record.kind == "remove":
        from .departures import remove_approved_member

        subject = session.get(BookMembership, (book_id, record.subject_user_id))
        if subject is None or not subject.active:
            raise ApiError("request_closed", 409)
        # Close first so the membership cleanup only cancels other open requests.
        close_request(session, record, principal.user_id, "approved")
        remove_approved_member(session, subject, principal.user_id)
    else:
        close_request(
            session, record, principal.user_id, "approved" if body.approve else "declined"
        )
    session.commit()


@router.delete("/{book_id}/requests/{request_id}", status_code=204)
def withdraw_request(
    book_id: UUID,
    request_id: UUID,
    request: Request,
    session: Session = Depends(get_session),
):
    principal = authenticated_request(session, request)
    assert_active_principal(session, principal)
    book_grant(session, principal, book_id, lock=True)
    record = request_for_book(session, book_id, request_id)
    if record.created_by != principal.user_id:
        raise ApiError("scope_forbidden", 403)
    close_request(session, record, principal.user_id, "cancelled")
    session.commit()
