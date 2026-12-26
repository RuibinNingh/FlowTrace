"""Match a person with an account that shares no book, once its owner agrees."""

from base64 import b64encode
from datetime import timedelta
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, Request
from sqlalchemy import select
from sqlalchemy.orm import Session

from flowtrace_server.admin.service import audit
from flowtrace_server.auth.dependencies import authenticated_request, get_session
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.models import User
from flowtrace_server.auth.service import assert_active_principal, digest, now, secret
from flowtrace_server.profiles.service import user_name
from flowtrace_server.sync.common import lock_scopes, run_transaction

from .models import Person, PersonLink, UserAvatar
from .schemas import KnownByList, PersonLinkIssued, PersonLinkPreview, PersonLinkToken
from .service import bump_persons, end_links

LINK_DAYS = 7
router = APIRouter(prefix="/api/v1", tags=["people"])


def _own_person(session, principal, person_id):
    assert_active_principal(session, principal)
    lock_scopes(session, {principal.user_id})
    person = session.get(Person, person_id, populate_existing=True)
    if person is None or person.user_id != principal.user_id:
        raise ApiError("not_found", 404)
    return person


def _open_link(session, principal, token):
    """The unused link and its person. Every reason it cannot be used looks alike."""
    found = session.execute(
        select(PersonLink, Person)
        .join(Person, Person.id == PersonLink.person_id)
        .where(PersonLink.token_hash == digest(token))
        .execution_options(populate_existing=True)
    ).one_or_none()
    if found is None:
        raise ApiError("person_link_expired", 422)
    link, person = found
    if link.revoked_at is not None or link.used_by is not None or link.expires_at <= now():
        raise ApiError("person_link_expired", 422)
    if person.user_id == principal.user_id:
        raise ApiError("person_link_own", 409)
    return link, person


@router.post("/persons/{person_id}/link", status_code=201, response_model=PersonLinkIssued)
def issue_link(person_id: UUID, request: Request, session: Session = Depends(get_session)):
    """Give out a new code. The previous unused one, or the consent it got, ends."""
    principal = authenticated_request(session, request)

    def write():
        person = _own_person(session, principal, person_id)
        if person.linked_user_id is not None:
            raise ApiError("person_already_linked", 409)
        end_links(session, person.id)
        token, stamp = secret(), now()
        link = PersonLink(
            id=uuid4(),
            person_id=person.id,
            token_hash=digest(token),
            created_at=stamp,
            expires_at=stamp + timedelta(days=LINK_DAYS),
        )
        session.add(link)
        person.revision = bump_persons(session, principal.user_id)
        audit(session, principal.user_id, "person.link_issued", person.id)
        return {"token": token, "expires_at": link.expires_at}

    return run_transaction(session, write)


@router.delete("/persons/{person_id}/link", status_code=204)
def withdraw_link(person_id: UUID, request: Request, session: Session = Depends(get_session)):
    principal = authenticated_request(session, request)

    def write():
        person = _own_person(session, principal, person_id)
        link = session.scalar(
            select(PersonLink).where(
                PersonLink.person_id == person.id,
                PersonLink.revoked_at.is_(None),
                PersonLink.used_by.is_(None),
            )
        )
        if link is not None:
            link.revoked_at = now()
            person.revision = bump_persons(session, principal.user_id)
            audit(session, principal.user_id, "person.link_withdrawn", person.id)

    run_transaction(session, write)


@router.post("/person-links/preview", response_model=PersonLinkPreview)
def preview_link(body: PersonLinkToken, request: Request, session: Session = Depends(get_session)):
    """Who asks. What they call the reader stays with them."""
    principal = authenticated_request(session, request)

    def read():
        assert_active_principal(session, principal, lock=False)
        link, person = _open_link(session, principal, body.token)
        avatar = session.get(UserAvatar, person.user_id)
        return {
            "name": user_name(session.get(User, person.user_id)),
            "avatar": b64encode(avatar.content).decode("ascii") if avatar else None,
            "expires_at": link.expires_at,
        }

    return run_transaction(session, read, repeatable=True)


@router.post("/person-links/accept", status_code=204)
def accept_link(body: PersonLinkToken, request: Request, session: Session = Depends(get_session)):
    principal = authenticated_request(session, request)

    def write():
        assert_active_principal(session, principal)
        _, person = _open_link(session, principal, body.token)
        lock_scopes(session, {person.user_id})
        link, person = _open_link(session, principal, body.token)
        link.used_by, link.used_at = principal.user_id, now()
        person.linked_user_id = principal.user_id
        person.revision = bump_persons(session, person.user_id)
        audit(session, principal.user_id, "person.link_accepted", link.id)

    run_transaction(session, write)


def _known_by(user_id):
    return (
        select(PersonLink, Person)
        .join(Person, Person.id == PersonLink.person_id)
        .where(
            PersonLink.used_by == user_id,
            PersonLink.revoked_at.is_(None),
            Person.linked_user_id == user_id,
        )
        .execution_options(populate_existing=True)
    )


@router.get("/person-links", response_model=KnownByList)
def known_by(request: Request, session: Session = Depends(get_session)):
    """Whom the reader allowed to mark them, by a link they accepted."""
    principal = authenticated_request(session, request)

    def read():
        assert_active_principal(session, principal, lock=False)
        return {
            "items": [
                {
                    "id": link.id,
                    "name": user_name(session.get(User, person.user_id)),
                    "since": link.used_at,
                }
                for link, person in session.execute(
                    _known_by(principal.user_id).order_by(PersonLink.used_at, PersonLink.id)
                )
            ]
        }

    return run_transaction(session, read, repeatable=True)


@router.delete("/person-links/{link_id}", status_code=204)
def stop_being_known(link_id: UUID, request: Request, session: Session = Depends(get_session)):
    principal = authenticated_request(session, request)
    query = _known_by(principal.user_id).where(PersonLink.id == link_id)

    def write():
        assert_active_principal(session, principal)
        found = session.execute(query).one_or_none()
        if found is None:
            raise ApiError("not_found", 404)
        lock_scopes(session, {found.Person.user_id})
        found = session.execute(query).one_or_none()
        if found is None:
            raise ApiError("not_found", 404)
        found.PersonLink.revoked_at = now()
        found.Person.linked_user_id = None
        found.Person.revision = bump_persons(session, found.Person.user_id)
        audit(session, principal.user_id, "person.link_ended", link_id)

    run_transaction(session, write)
