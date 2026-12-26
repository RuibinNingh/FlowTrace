from collections import deque
from io import BytesIO
from threading import Lock
from time import monotonic
from uuid import UUID

from PIL import Image, ImageOps
from sqlalchemy import select
from sqlalchemy.orm import aliased

from flowtrace_server.attachments.images import clean_webp, decoded_image
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.service import PASSWORDS
from flowtrace_server.books.models import Book, BookMembership

PASSWORD_WINDOW_SECONDS = 15 * 60
PASSWORD_WINDOW_FAILURES = 5
CLOSED_NAME = "已注销的人"
_failures = {}
_failures_lock = Lock()


def verify_current_password(user, password):
    # Callers hold the user lock across verification and the write.
    stamp = monotonic()
    with _failures_lock:
        for key in list(_failures):
            failures = _failures[key]
            while failures and failures[0] <= stamp - PASSWORD_WINDOW_SECONDS:
                failures.popleft()
            if not failures:
                del _failures[key]
        if len(_failures.get(user.id, ())) >= PASSWORD_WINDOW_FAILURES:
            raise ApiError("password_rate_limited", 429)
    if not PASSWORDS.verify(password, user.password_hash):
        with _failures_lock:
            _failures.setdefault(user.id, deque()).append(stamp)
        raise ApiError("password_incorrect", 403)
    with _failures_lock:
        _failures.pop(user.id, None)


def prepare_avatar(data: bytes, media_type: str) -> bytes:
    with decoded_image(lambda: BytesIO(data), media_type) as image:
        cropped = ImageOps.fit(image, (256, 256), method=Image.Resampling.LANCZOS)
        for quality in (82, 70, 55, 40, 25):
            content = clean_webp(cropped, quality)
            if len(content) <= 65_536:
                return content
    raise ApiError("avatar_too_large", 413)


def share_book(session, viewer_id: UUID, subject_id: UUID) -> bool:
    viewer = aliased(BookMembership)
    subject = aliased(BookMembership)
    return (
        session.scalar(
            select(Book.id)
            .join(viewer, viewer.book_id == Book.id)
            .join(subject, subject.book_id == Book.id)
            .where(
                viewer.user_id == viewer_id,
                subject.user_id == subject_id,
                viewer.active.is_(True),
                subject.active.is_(True),
                Book.deleted.is_(False),
            )
            .limit(1)
        )
        is not None
    )


def user_name(user):
    if user.closing_at is not None:
        return CLOSED_NAME
    return user.display_name or user.username


def profile_info(user):
    return {
        "id": str(user.id),
        "username": user.username,
        "enabled": user.enabled,
        "display_name": user.display_name,
        "avatar_version": user.avatar_version,
    }
