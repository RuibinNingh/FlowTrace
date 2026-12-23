from datetime import UTC
from uuid import UUID

from fastapi import APIRouter, Depends, Query, Request
from sqlalchemy.orm import Session

from flowtrace_server.ai_access import service, writing
from flowtrace_server.ai_access.models import AiKey
from flowtrace_server.ai_access.permissions import AVAILABLE_PERMISSIONS
from flowtrace_server.ai_access.schemas import (
    AiChangeInfo,
    AiChangeList,
    AiKeyCreated,
    AiKeyInput,
    AiKeyList,
    AiUndoResult,
)
from flowtrace_server.ai_access.tools import explained
from flowtrace_server.auth.dependencies import authenticated_request, get_session
from flowtrace_server.auth.models import UserSession
from flowtrace_server.auth.service import now

router = APIRouter(prefix="/api/v1/ai-keys", tags=["ai-keys"])
changes_router = APIRouter(prefix="/api/v1/ai-changes", tags=["ai-keys"])


def described(key: AiKey, record: UserSession) -> dict:
    return {
        "id": key.session_id,
        "name": key.name,
        "hint": key.hint,
        "permissions": key.permissions,
        "all_books": key.all_books,
        "book_ids": key.book_ids,
        "status": service.key_status(record, now()),
        "created_at": record.created_at.astimezone(UTC),
        "expires_at": record.expires_at.astimezone(UTC),
        "last_used_at": key.last_used_at and key.last_used_at.astimezone(UTC),
    }


@router.get("", response_model=AiKeyList, operation_id="list_ai_keys")
def list_ai_keys(request: Request, session: Session = Depends(get_session)):
    principal = authenticated_request(session, request)
    return {
        "items": [described(*row) for row in service.list_keys(session, principal.user_id)],
        "available_permissions": AVAILABLE_PERMISSIONS,
    }


@router.post("", status_code=201, response_model=AiKeyCreated, operation_id="create_ai_key")
def create_ai_key(body: AiKeyInput, request: Request, session: Session = Depends(get_session)):
    principal = authenticated_request(session, request)
    raw, key, record = service.create_key(session, principal, body)
    session.commit()
    return {"key": raw, "item": described(key, record)}


@router.delete("/{key_id}", status_code=204, operation_id="revoke_ai_key")
def revoke_ai_key(key_id: UUID, request: Request, session: Session = Depends(get_session)):
    principal = authenticated_request(session, request)
    service.revoke_key(session, principal, key_id)
    session.commit()


@changes_router.get("", response_model=AiChangeList, operation_id="list_ai_changes")
def list_ai_changes(
    request: Request,
    offset: int = Query(default=0, ge=0, le=10000),
    limit: int = Query(default=20, ge=1, le=50),
    session: Session = Depends(get_session),
):
    principal = authenticated_request(session, request)
    return writing.list_changes(session, principal, offset=offset, limit=limit)


@changes_router.get("/{change_id}", response_model=AiChangeInfo, operation_id="get_ai_change")
def get_ai_change(change_id: UUID, request: Request, session: Session = Depends(get_session)):
    principal = authenticated_request(session, request)
    return writing.get_change(session, principal, change_id)


@changes_router.post(
    "/{change_id}/undo", response_model=AiUndoResult, operation_id="undo_ai_change"
)
def undo_ai_change(change_id: UUID, request: Request, session: Session = Depends(get_session)):
    principal = authenticated_request(session, request)
    return explained(writing.undo_change(session, principal, change_id))
