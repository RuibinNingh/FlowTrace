"""Membership state and approval transitions, serialized by the book scope."""

from datetime import timedelta
from uuid import UUID, uuid4

from sqlalchemy import or_, select, update
from sqlalchemy.orm import Session

from flowtrace_server.admin.service import audit
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.service import assert_active_principal, digest, now, secret
from flowtrace_server.books.models import Book, BookInvite, BookMembership, SyncScope
from flowtrace_server.books.permissions import authorize_scope
from flowtrace_server.people.models import BookDeparture, BookRequest
from flowtrace_server.sync.common import lock_scopes

from .activities import record_if_shared


def active_members(session, book_id):
    return list(
        session.scalars(
            select(BookMembership)
            .where(BookMembership.book_id == book_id, BookMembership.active.is_(True))
            .execution_options(populate_existing=True)
        )
    )


def lock_scope_set(session, ids):
    lock_scopes(session, set(ids))


def change_permission(session, book_id, user_id):
    for identifier in {book_id, user_id}:
        session.get(SyncScope, identifier).permission_version += 1


def book_grant(session, principal, book_id, *, write=False, lock=False):
    grant = authorize_scope(session, principal, book_id, write=write, lock=lock)
    if grant.scope.kind != "book":
        raise ApiError("scope_forbidden", 403)
    return grant


def settle_membership(session, book_id, departing_user=None):
    session.flush()
    members = active_members(session, book_id)
    book = session.get(Book, book_id)
    book.shared = len(members) >= 2
    book.people_version += 1
    if members and not any(member.role == "owner" for member in members):
        first = min(
            members,
            key=lambda member: (
                member.role == "viewer",
                member.joined_at or book.created_at,
                member.user_id,
            ),
        )
        first.role = "owner"
    filters = [BookRequest.book_id == book_id, BookRequest.state == "open"]
    if len(members) > 1:
        if departing_user is None:
            return
        filters.append(
            or_(
                BookRequest.created_by == departing_user,
                BookRequest.subject_user_id == departing_user,
            )
        )
    cancelled = session.execute(
        update(BookRequest)
        .where(*filters)
        .values(state="cancelled", decided_at=now())
        .returning(BookRequest.invite_id)
    ).scalars()
    session.execute(
        update(BookInvite)
        .where(
            BookInvite.id.in_([identifier for identifier in cancelled if identifier is not None])
        )
        .values(revoked_at=now())
    )


def live_invites(book_id):
    return select(BookInvite).where(
        BookInvite.book_id == book_id,
        BookInvite.revoked_at.is_(None),
        BookInvite.consumed_by.is_(None),
        BookInvite.expires_at > now(),
    )


def _request(session, book_id, actor, kind, *, invite=None, subject=None):
    stamp = now()
    subject_filter = (
        BookRequest.invite_id == invite.id if invite else BookRequest.subject_user_id == subject
    )
    existing = session.scalar(
        select(BookRequest).where(
            BookRequest.book_id == book_id,
            BookRequest.kind == kind,
            BookRequest.state == "open",
            subject_filter,
        )
    )
    if existing is not None and existing.expires_at > stamp:
        return existing
    if existing is not None:
        existing.state, existing.decided_at = "cancelled", stamp
        session.flush()
    expiry = stamp + timedelta(days=7)
    record = BookRequest(
        id=uuid4(),
        book_id=book_id,
        kind=kind,
        created_by=actor,
        created_at=stamp,
        expires_at=min(expiry, invite.expires_at) if invite else expiry,
        state="open",
        invite_id=invite.id if invite else None,
        subject_user_id=subject,
    )
    session.add(record)
    session.get(Book, book_id).people_version += 1
    audit(session, actor, "book.request_created", book_id)
    record_if_shared(
        session, book_id, actor, "request.opened", entity_id=subject, data={"request": kind}
    )
    return record


def create_invite(session: Session, principal, book_id: UUID, role: str, days: int):
    assert_active_principal(session, principal)
    book_grant(session, principal, book_id, write=True, lock=True)
    if role != "editor":
        raise ApiError("role_not_offered", 409)
    if len(list(session.scalars(live_invites(book_id).limit(10)))) == 10:
        raise ApiError("invite_limit", 409)
    stamp = now()
    token = secret()
    record = BookInvite(
        id=uuid4(),
        book_id=book_id,
        token_hash=digest(token),
        role=role,
        created_by=principal.user_id,
        created_at=stamp,
        expires_at=stamp + timedelta(days=days),
    )
    session.add(record)
    waiting = len(active_members(session, book_id)) > 1
    if waiting:
        # The request refers to the new invitation.
        session.flush()
        _request(session, book_id, principal.user_id, "invite", invite=record)
    else:
        session.get(Book, book_id).people_version += 1
    audit(session, principal.user_id, "book.invite", book_id)
    return token, record, waiting


def lookup_invite(session, token):
    invite = session.scalar(select(BookInvite).where(BookInvite.token_hash == digest(token)))
    if invite is None:
        raise ApiError("book_invite_invalid", 422)
    return invite


def check_invite(session, invite, *, allow_consumed_by=None):
    if (
        invite.revoked_at is not None
        or invite.expires_at <= now()
        or (invite.consumed_by is not None and invite.consumed_by != allow_consumed_by)
        or session.scalar(select(Book.deleted).where(Book.id == invite.book_id)) is not False
        or not session.scalar(
            select(BookMembership.active).where(
                BookMembership.book_id == invite.book_id,
                BookMembership.user_id == invite.created_by,
            )
        )
    ):
        raise ApiError("book_invite_invalid", 422)


def join_invite(session, principal, token):
    assert_active_principal(session, principal)
    invitation = lookup_invite(session, token)
    lock_scope_set(session, [invitation.book_id, principal.user_id])
    session.refresh(invitation)
    check_invite(session, invitation, allow_consumed_by=principal.user_id)
    membership = session.get(BookMembership, (invitation.book_id, principal.user_id))
    if membership is not None and membership.active:
        return {"book_id": str(invitation.book_id), "role": membership.role, "replayed": True}
    if invitation.consumed_by is not None:
        raise ApiError("book_invite_invalid", 422)
    if (
        session.scalar(
            select(BookDeparture.id)
            .where(
                or_(
                    (BookDeparture.book_id == invitation.book_id)
                    & (BookDeparture.user_id == principal.user_id),
                    BookDeparture.target_book_id == invitation.book_id,
                ),
                BookDeparture.state == "running",
            )
            .limit(1)
        )
        is not None
    ):
        raise ApiError("book_leaving", 409)
    if len(active_members(session, invitation.book_id)) > 1 and invitation.approved_by is None:
        _request(session, invitation.book_id, invitation.created_by, "invite", invite=invitation)
        session.commit()
        raise ApiError("book_invite_waiting", 409)
    stamp = now()
    if membership is None:
        membership = BookMembership(book_id=invitation.book_id, user_id=principal.user_id)
        session.add(membership)
    membership.active = True
    membership.role = invitation.role
    membership.joined_at = stamp
    membership.left_at = membership.left_name = membership.proxy_until = None
    membership.open_edits, membership.proxy_consent = False, "none"
    invitation.consumed_by = principal.user_id
    change_permission(session, invitation.book_id, principal.user_id)
    settle_membership(session, invitation.book_id)
    audit(session, principal.user_id, "book.join", invitation.book_id)
    record_if_shared(
        session,
        invitation.book_id,
        principal.user_id,
        "member.joined",
        entity_id=principal.user_id,
    )
    session.commit()
    return {"book_id": str(invitation.book_id), "role": membership.role, "replayed": False}


def request_removal(session, principal, book_id, subject):
    assert_active_principal(session, principal)
    book_grant(session, principal, book_id, write=True, lock=True)
    members = {member.user_id for member in active_members(session, book_id)}
    if subject not in members:
        raise ApiError("not_found", 404)
    if principal.user_id == subject or not members - {principal.user_id, subject}:
        raise ApiError("book_removal_impossible", 409)
    return _request(session, book_id, principal.user_id, "remove", subject=subject)


def request_for_book(session, book_id, request_id):
    record = session.get(BookRequest, request_id, populate_existing=True)
    if record is None or record.book_id != book_id:
        raise ApiError("not_found", 404)
    if record.state != "open" or record.expires_at <= now():
        raise ApiError("request_closed", 409)
    return record


def close_request(session, record, actor, state):
    record.state, record.decided_by, record.decided_at = state, actor, now()
    session.get(Book, record.book_id).people_version += 1
    if record.invite_id is not None:
        invite = session.get(BookInvite, record.invite_id)
        if state == "approved":
            check_invite(session, invite)
            invite.approved_by, invite.approved_at = actor, record.decided_at
        else:
            invite.revoked_at = record.decided_at
    audit(session, actor, "book.request_" + state, record.book_id)
    record_if_shared(
        session,
        record.book_id,
        actor,
        "request." + state,
        entity_id=record.subject_user_id,
        data={"request": record.kind},
    )


def update_membership(session, principal, book_id, user_id, role):
    assert_active_principal(session, principal)
    book_grant(session, principal, book_id, write=True)
    lock_scope_set(session, [book_id, user_id])
    book_grant(session, principal, book_id, write=True)
    member = session.get(BookMembership, (book_id, user_id), populate_existing=True)
    if member is None or not member.active:
        raise ApiError("not_found", 404)
    if role is None:
        raise ApiError("book_approval_required", 409)
    if role != "editor" or member.role != "viewer":
        raise ApiError("role_not_offered", 409)
    member.role = "editor"
    change_permission(session, book_id, user_id)
    session.get(Book, book_id).people_version += 1
    audit(session, principal.user_id, "book.member_role", user_id)
