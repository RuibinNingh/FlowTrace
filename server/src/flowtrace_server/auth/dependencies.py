from dataclasses import dataclass
from uuid import UUID

from fastapi import Depends, Request
from sqlalchemy.orm import Session

from flowtrace_server.api.errors import ServiceUnavailable
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.diagnostics import annotate

# Sessions of the FlowTrace apps. Only these may call the ordinary API; an
# administrator page session or an AI key must never pass as one of them.
CLIENT_PURPOSES = frozenset({"api_native", "api_web"})
# Read services an AI key may also reach. They must check the key's grant, which
# ``authorize_scope`` does; a service not using this set keeps rejecting keys.
READER_PURPOSES = CLIENT_PURPOSES | {"mcp"}
WRITE_PERMISSIONS = {
    "bill": "bills.write",
    "category": "catalog.write",
    "tag": "catalog.write",
    "budget": "catalog.write",
    "account": "assets.write",
    "book": "books.manage",
}


@dataclass(frozen=True)
class KeyGrant:
    """The limits of an AI key. ``book_ids`` is None when it covers every book."""

    permissions: frozenset[str]
    book_ids: frozenset[UUID] | None
    # Set only by ``ai_access.writing`` once a tool's own checks have passed.
    # A bill may then change the balance of the private account it already uses,
    # even when the key is not allowed to see that account.
    writing: bool = False

    def may_write(
        self, entity_type: str, action: str, *, moving: bool = False, adjusting: bool = False
    ) -> bool:
        if entity_type == "book" and action == "create" and self.book_ids is not None:
            return False  # A key for chosen books could not even see the new one.
        needed = {WRITE_PERMISSIONS[entity_type]}
        if moving:
            needed = {"books.manage"}
        elif adjusting:
            needed = {"assets.write"}
        elif action == "delete" and entity_type != "book":  # Only empty books can go.
            needed.add("delete")
        return needed <= self.permissions

    def covers_book(self, book_id: UUID | None) -> bool:
        return self.book_ids is None or book_id in self.book_ids


@dataclass(frozen=True)
class Principal:
    user_id: UUID
    session_id: UUID
    client_id: UUID
    purpose: str
    roles: frozenset[str]
    grant: KeyGrant | None = None  # Set for every AI key, never for an app session.


def get_session(request: Request):
    engine = request.app.state.engine
    if engine is None:
        raise ServiceUnavailable
    with Session(engine, expire_on_commit=False) as session:
        yield session


def access_from_request(request: Request) -> str:
    value = request.headers.get("authorization", "")
    if not value.startswith("Bearer ") or len(value) > 256:
        raise ApiError("authentication_required", 401)
    return value[7:]


def get_principal(request: Request, session: Session = Depends(get_session)) -> Principal:
    return authenticated_request(session, request)


def authenticated_request(session: Session, request: Request) -> Principal:
    import secrets

    from flowtrace_server.auth.models import UserSession
    from flowtrace_server.auth.router import require_origin
    from flowtrace_server.auth.service import authenticate_access, digest

    principal = authenticate_access(session, access_from_request(request))
    annotate(user_id=str(principal.user_id))
    if principal.purpose == "api_web" and request.method not in {"GET", "HEAD", "OPTIONS"}:
        require_origin(request)
        supplied = request.headers.get("x-csrf-token", "")
        record = session.get(UserSession, principal.session_id)
        if not supplied or not secrets.compare_digest(digest(supplied), record.csrf_hash):
            raise ApiError("csrf_invalid", 403)
    return principal
