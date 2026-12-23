from dataclasses import dataclass
from datetime import datetime, timedelta
from uuid import UUID, uuid4

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from flowtrace_server.admin.service import audit
from flowtrace_server.ai_access.models import AiKey
from flowtrace_server.ai_access.permissions import (
    ALL_PERMISSIONS,
    AVAILABLE_PERMISSIONS,
    is_coherent,
    is_full_access,
)
from flowtrace_server.ai_access.schemas import AiKeyInput
from flowtrace_server.auth.dependencies import Principal
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.models import User, UserSession
from flowtrace_server.auth.service import (
    PASSWORDS,
    assert_active_principal,
    digest,
    now,
    secret,
)
from flowtrace_server.books.models import Book, BookMembership

KEY_PURPOSE = "mcp"
# A fixed prefix lets secret scanners and people recognize a leaked key.
KEY_PREFIX = "ftk_"
MAX_ACTIVE_KEYS = 20
USED_PRECISION = timedelta(minutes=1)


@dataclass(frozen=True)
class KeyGrant:
    """``book_ids`` is None when the key covers every book, including later ones."""

    permissions: frozenset[str]
    book_ids: frozenset[UUID] | None


def create_key(
    session: Session, principal: Principal, body: AiKeyInput
) -> tuple[str, AiKey, UserSession]:
    assert_active_principal(session, principal)  # Locks the user row: one creation at a time.
    permissions, book_ids = frozenset(body.permissions), frozenset(body.book_ids)
    if body.all_books == bool(book_ids):
        raise ApiError("ai_key_books_invalid", 422)
    if not is_coherent(permissions):
        raise ApiError("ai_key_permissions_invalid", 422)
    if is_full_access(permissions, body.all_books):
        user = session.get(User, principal.user_id)
        if body.password is None or not PASSWORDS.verify(body.password, user.password_hash):
            raise ApiError("reauthentication_failed", 403)
    if not permissions.issubset(AVAILABLE_PERMISSIONS):
        raise ApiError("ai_key_permission_unavailable", 422)
    if book_ids:
        visible = set(
            session.scalars(
                select(BookMembership.book_id)
                .join(Book, Book.id == BookMembership.book_id)
                .where(
                    BookMembership.book_id.in_(book_ids),
                    BookMembership.user_id == principal.user_id,
                    BookMembership.active.is_(True),
                    Book.deleted.is_(False),
                )
            )
        )
        if visible != book_ids:
            raise ApiError("scope_forbidden", 403)
    stamp = now()
    active = session.scalar(
        select(func.count())
        .select_from(UserSession)
        .where(
            UserSession.user_id == principal.user_id,
            UserSession.purpose == KEY_PURPOSE,
            UserSession.revoked_at.is_(None),
            UserSession.expires_at > stamp,
        )
    )
    if active >= MAX_ACTIVE_KEYS:
        raise ApiError("ai_key_limit", 409)
    raw = KEY_PREFIX + secret()
    expiry = stamp + timedelta(days=body.days)
    record = UserSession(
        id=uuid4(),
        user_id=principal.user_id,
        client_id=uuid4(),
        device_name=body.name,
        purpose=KEY_PURPOSE,
        access_hash=digest(raw),
        csrf_hash=None,
        created_at=stamp,
        access_expires_at=expiry,
        expires_at=expiry,
        idle_expires_at=expiry,
        revoked_at=None,
    )
    session.add(record)
    session.flush()
    key = AiKey(
        session_id=record.id,
        user_id=principal.user_id,
        name=body.name,
        hint=raw[-4:],
        permissions=[value for value in ALL_PERMISSIONS if value in permissions],
        all_books=body.all_books,
        book_ids=sorted(map(str, book_ids)),
        last_used_at=None,
    )
    session.add(key)
    audit(session, principal.user_id, "ai_key.create", record.id, permissions=len(permissions))
    session.flush()
    return raw, key, record


def list_keys(session: Session, user_id: UUID) -> list[tuple[AiKey, UserSession]]:
    return [
        (key, record)
        for key, record in session.execute(
            select(AiKey, UserSession)
            .join(UserSession, UserSession.id == AiKey.session_id)
            .where(AiKey.user_id == user_id)
            .order_by(UserSession.created_at.desc(), UserSession.id)
        )
    ]


def revoke_key(session: Session, principal: Principal, key_id: UUID) -> None:
    assert_active_principal(session, principal)
    record = session.scalar(
        select(UserSession)
        .join(AiKey, AiKey.session_id == UserSession.id)
        .where(UserSession.id == key_id, AiKey.user_id == principal.user_id)
        .with_for_update(of=UserSession)
    )
    if record is None:
        raise ApiError("not_found", 404)
    if record.revoked_at is None:
        record.revoked_at = now()
        audit(session, principal.user_id, "ai_key.revoke", record.id)


def authenticate_key(session: Session, raw_key: str) -> tuple[Principal, KeyGrant]:
    """The only way an AI key becomes a principal. The caller commits the use time."""
    if not raw_key.startswith(KEY_PREFIX) or len(raw_key) > 128:
        raise ApiError("authentication_required", 401)
    found = session.execute(
        select(UserSession, AiKey)
        .join(AiKey, AiKey.session_id == UserSession.id)
        .where(UserSession.access_hash == digest(raw_key), UserSession.purpose == KEY_PURPOSE)
    ).one_or_none()
    if found is None:
        raise ApiError("authentication_required", 401)
    record, key = found
    # Management roles never travel with a key.
    principal = Principal(record.user_id, record.id, record.client_id, record.purpose, frozenset())
    assert_active_principal(session, principal, lock=False)
    stamp = now()
    if key.last_used_at is None or stamp - key.last_used_at >= USED_PRECISION:
        key.last_used_at = stamp
    return principal, KeyGrant(
        frozenset(key.permissions),
        None if key.all_books else frozenset(map(UUID, key.book_ids)),
    )


def key_status(record: UserSession, stamp: datetime) -> str:
    if record.revoked_at is not None:
        return "revoked"
    return "expired" if record.expires_at <= stamp else "active"
