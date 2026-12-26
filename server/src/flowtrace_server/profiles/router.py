from hashlib import sha256
from uuid import UUID

from fastapi import APIRouter, Depends, Request, Response
from pydantic import Field
from sqlalchemy import func, select, update
from sqlalchemy.orm import Session

from flowtrace_server.admin.service import audit
from flowtrace_server.api.schemas import ErrorResponse, StrictModel
from flowtrace_server.auth.dependencies import authenticated_request, get_session
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.models import User, UserSession
from flowtrace_server.auth.schemas import UserInfo
from flowtrace_server.auth.service import PASSWORDS, assert_active_principal, now
from flowtrace_server.people.models import UserAvatar
from flowtrace_server.sync.common import run_transaction

from .naming import clean_name
from .service import prepare_avatar, profile_info, share_book, verify_current_password

router = APIRouter(prefix="/api/v1/users", tags=["profiles"])
MAX_AVATAR_UPLOAD = 1024 * 1024


class ProfilePatch(StrictModel):
    display_name: str | None = Field(max_length=160)


class PasswordChange(StrictModel):
    current_password: str = Field(min_length=1, max_length=256, repr=False)
    new_password: str = Field(min_length=12, max_length=256, repr=False)
    stop_ai_keys: bool = False


class PasswordResult(StrictModel):
    active_ai_keys: int


@router.patch("/me", response_model=UserInfo)
def update_profile(body: ProfilePatch, request: Request, session: Session = Depends(get_session)):
    principal = authenticated_request(session, request)
    assert_active_principal(session, principal)
    user = session.get(User, principal.user_id)
    name = clean_name(body.display_name) if body.display_name is not None else None
    if user.display_name != name:
        user.display_name = name
        user.profile_version += 1
        audit(session, user.id, "profile.rename", user.id)
    result = profile_info(user)
    session.commit()
    return result


@router.put(
    "/me/avatar",
    response_model=UserInfo,
    openapi_extra={
        "requestBody": {
            "required": True,
            "content": {
                media: {"schema": {"type": "string", "format": "binary"}}
                for media in ("image/jpeg", "image/png", "image/webp")
            },
        }
    },
)
async def put_avatar(request: Request, session: Session = Depends(get_session)):
    principal = authenticated_request(session, request)
    data = bytearray()
    async for chunk in request.stream():
        data.extend(chunk)
        if len(data) > MAX_AVATAR_UPLOAD:
            raise ApiError("avatar_too_large", 413)
    from starlette.concurrency import run_in_threadpool

    content = await run_in_threadpool(
        prepare_avatar, bytes(data), request.headers.get("content-type", "").split(";", 1)[0]
    )
    assert_active_principal(session, principal)
    user = session.get(User, principal.user_id)
    checksum = sha256(content).hexdigest()
    avatar = session.get(UserAvatar, user.id)
    if avatar is None or avatar.sha256 != checksum:
        if avatar is None:
            avatar = UserAvatar(user_id=user.id)
            session.add(avatar)
        avatar.content = content
        avatar.size_bytes = len(content)
        avatar.sha256 = checksum
        avatar.updated_at = now()
        user.avatar_version = checksum[:16]
        user.profile_version += 1
        audit(session, user.id, "profile.avatar_set", user.id)
    result = profile_info(user)
    session.commit()
    return result


@router.delete("/me/avatar", status_code=204)
def remove_avatar(request: Request, session: Session = Depends(get_session)):
    principal = authenticated_request(session, request)
    assert_active_principal(session, principal)
    user = session.get(User, principal.user_id)
    avatar = session.get(UserAvatar, user.id)
    if avatar is not None:
        session.delete(avatar)
        user.avatar_version = None
        user.profile_version += 1
        audit(session, user.id, "profile.avatar_removed", user.id)
    session.commit()


@router.get(
    "/{user_id}/avatar",
    response_class=Response,
    responses={
        200: {"content": {"image/webp": {"schema": {"type": "string", "format": "binary"}}}}
    },
)
def get_avatar(user_id: UUID, request: Request, session: Session = Depends(get_session)):
    principal = authenticated_request(session, request)

    def read():
        assert_active_principal(session, principal, lock=False)
        if user_id != principal.user_id and not share_book(session, principal.user_id, user_id):
            raise ApiError("not_found", 404)
        avatar = session.get(UserAvatar, user_id)
        if avatar is None:
            raise ApiError("not_found", 404)
        return Response(avatar.content, media_type="image/webp")

    return run_transaction(session, read, repeatable=True)


@router.post(
    "/me/password", response_model=PasswordResult, responses={429: {"model": ErrorResponse}}
)
def change_password(
    body: PasswordChange, request: Request, session: Session = Depends(get_session)
):
    principal = authenticated_request(session, request)
    assert_active_principal(session, principal)
    user = session.get(User, principal.user_id)
    verify_current_password(user, body.current_password)
    if body.current_password == body.new_password:
        raise ApiError("password_unchanged", 422)
    user.password_hash = PASSWORDS.hash(body.new_password)
    stamp = now()
    revoked = update(UserSession).where(
        UserSession.user_id == user.id,
        UserSession.id != principal.session_id,
        UserSession.revoked_at.is_(None),
    )
    if not body.stop_ai_keys:
        revoked = revoked.where(UserSession.purpose != "mcp")
    session.execute(revoked.values(revoked_at=stamp))
    remaining = session.scalar(
        select(func.count())
        .select_from(UserSession)
        .where(
            UserSession.user_id == user.id,
            UserSession.purpose == "mcp",
            UserSession.revoked_at.is_(None),
            UserSession.expires_at > stamp,
        )
    )
    audit(session, user.id, "profile.password_changed", user.id)
    session.commit()
    return {"active_ai_keys": remaining}
