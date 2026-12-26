from uuid import UUID

from fastapi import APIRouter, Depends, Query, Request
from sqlalchemy import or_, select
from sqlalchemy.orm import Session

from flowtrace_server.admin.service import audit
from flowtrace_server.auth.dependencies import authenticated_request, get_session
from flowtrace_server.auth.service import assert_active_principal, now
from flowtrace_server.books.membership import book_grant
from flowtrace_server.books.models import Book, BookMembership
from flowtrace_server.sync.attribution import attribution
from flowtrace_server.sync.common import run_transaction
from flowtrace_server.sync.models import SyncEntity

from .schemas import (
    AttributionPage,
    BookSettings,
    PeopleResult,
    PersonCreate,
    PersonList,
    PersonMutation,
    PersonPatch,
)
from .service import mutate_person, person_list, read_people

router = APIRouter(prefix="/api/v1", tags=["people"])


@router.get("/people", response_model=PeopleResult)
def people(
    request: Request,
    after: str | None = Query(None, pattern="^[0-9a-f]{64}$"),
    session: Session = Depends(get_session),
):
    return read_people(session, authenticated_request(session, request), after)


@router.get("/persons", response_model=PersonList)
def persons(request: Request, session: Session = Depends(get_session)):
    principal = authenticated_request(session, request)

    def read():
        assert_active_principal(session, principal, lock=False)
        return person_list(session, principal.user_id)

    return run_transaction(session, read, repeatable=True)


@router.post("/persons", status_code=201, response_model=PersonList)
def person_create(body: PersonCreate, request: Request, session: Session = Depends(get_session)):
    return mutate_person(session, authenticated_request(session, request), "create", body, body.id)


@router.patch("/persons/{person_id}", response_model=PersonList)
def person_patch(
    person_id: UUID,
    body: PersonPatch,
    request: Request,
    session: Session = Depends(get_session),
):
    return mutate_person(
        session, authenticated_request(session, request), "update", body, person_id
    )


@router.delete("/persons/{person_id}", response_model=PersonList)
def person_delete(
    person_id: UUID,
    body: PersonMutation,
    request: Request,
    session: Session = Depends(get_session),
):
    return mutate_person(
        session, authenticated_request(session, request), "delete", body, person_id
    )


@router.patch("/books/{book_id}/me", status_code=204)
def book_settings(
    book_id: UUID,
    body: BookSettings,
    request: Request,
    session: Session = Depends(get_session),
):
    principal = authenticated_request(session, request)
    assert_active_principal(session, principal)
    book_grant(session, principal, book_id, write=True, lock=True)
    member = session.get(BookMembership, (book_id, principal.user_id))
    if body.open_edits is not None:
        member.open_edits = body.open_edits
    if body.proxy is not None:
        if body.proxy:
            member.proxy_consent, member.proxy_until = "on", None
        else:
            if member.proxy_consent == "on":
                member.proxy_until = now()
            member.proxy_consent = "off"
    if session.is_modified(member):
        session.get(Book, book_id).people_version += 1
        audit(session, principal.user_id, "book.personal_settings", book_id)
    session.commit()


@router.get("/books/{book_id}/attributions", response_model=AttributionPage)
def attributions(
    book_id: UUID,
    request: Request,
    after: UUID | None = None,
    limit: int = Query(1000, ge=1, le=1000),
    session: Session = Depends(get_session),
):
    principal = authenticated_request(session, request)

    def read():
        assert_active_principal(session, principal, lock=False)
        book_grant(session, principal, book_id)
        query = select(SyncEntity).where(
            SyncEntity.scope_id == book_id,
            SyncEntity.entity_type == "bill",
            SyncEntity.deleted.is_(False),
            or_(
                SyncEntity.payer_kind.is_not(None),
                SyncEntity.recorded_by_user_id.is_not(None),
                SyncEntity.edited_by_user_id.is_not(None),
            ),
        )
        if after is not None:
            query = query.where(SyncEntity.id > after)
        rows = list(session.scalars(query.order_by(SyncEntity.id).limit(limit + 1)))
        return {
            "items": [
                {"bill_id": row.id, "revision": str(row.revision), "attribution": attribution(row)}
                for row in rows[:limit]
            ],
            "next": rows[limit - 1].id if len(rows) > limit else None,
        }

    return run_transaction(session, read, repeatable=True)
