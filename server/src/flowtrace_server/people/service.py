from collections import defaultdict

from sqlalchemy import func, select, update

from flowtrace_server.admin.service import audit
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.models import User
from flowtrace_server.auth.service import assert_active_principal, now
from flowtrace_server.books.models import Book, BookMembership, SyncScope
from flowtrace_server.persistence.mutation import mutation_hash, replay_mutation
from flowtrace_server.profiles.naming import clean_name
from flowtrace_server.profiles.service import share_book, user_name
from flowtrace_server.sync.canonical import content_hash
from flowtrace_server.sync.common import RetryScopeSet, lock_scopes, run_transaction
from flowtrace_server.sync.models import SyncEntity

from .models import (
    BookDeparture,
    BookRequest,
    Favor,
    Person,
    PersonLink,
    PersonReceipt,
    PersonState,
)


def private_change(session, principal, command, digest, work, *, affected=set, project=None):
    """Run one replayable change of the caller's own list.

    ``affected`` names the books whose people change with it, and is asked again
    once they are locked. ``work`` gets the next revision and returns the result.
    ``project`` checks current visibility on both fresh and replayed responses.
    """
    actor = principal.user_id

    def write():
        assert_active_principal(session, principal)
        books = affected()
        lock_scopes(session, {actor, *books})
        receipt = session.get(PersonReceipt, (actor, command.operation_id))
        if receipt is not None:
            result = replay_mutation(receipt, digest)
            return project(result) if project else result
        if not affected().issubset(books):
            raise RetryScopeSet
        result = work(books, bump_persons(session, actor))
        session.add(
            PersonReceipt(
                user_id=actor,
                operation_id=command.operation_id,
                content_hash=digest,
                result=result,
                created_at=now(),
            )
        )
        return project(result) if project else result

    return run_transaction(session, write)


def bump_persons(session, user_id):
    """The caller holds that user's scope."""
    state = session.get(PersonState, user_id, populate_existing=True)
    if state is None:
        state = PersonState(user_id=user_id, revision=0)
        session.add(state)
    state.revision += 1
    return state.revision


def person_list(session, user_id):
    state = session.get(PersonState, user_id)
    rows = list(
        session.scalars(select(Person).where(Person.user_id == user_id).order_by(Person.id))
    )
    links = {
        link.person_id: link
        for link in session.scalars(
            select(PersonLink)
            .join(Person, Person.id == PersonLink.person_id)
            .where(Person.user_id == user_id, PersonLink.revoked_at.is_(None))
        )
    }
    names = {}
    for row in rows:
        linked, link = row.linked_user_id, links.get(row.id)
        if linked is not None and (
            (link is not None and link.used_by == linked) or share_book(session, user_id, linked)
        ):
            names[row.id] = user_name(session.get(User, linked))
    stamp = now()
    return {
        "revision": str(state.revision if state else 0),
        "persons": [
            {
                field: getattr(row, field)
                for field in (
                    "id",
                    "name",
                    "linked_user_id",
                    "archived_at",
                    "created_at",
                    "revision",
                )
            }
            | {
                "revision": str(row.revision),
                "linked_name": names.get(row.id),
                "link_expires_at": links[row.id].expires_at
                if row.id in links
                and links[row.id].used_by is None
                and links[row.id].expires_at > stamp
                else None,
            }
            for row in rows
        ],
    }


def _using_books(session, person_id):
    return set(
        session.scalars(
            select(SyncEntity.scope_id)
            .where(SyncEntity.payer_person_id == person_id, SyncEntity.deleted.is_(False))
            .distinct()
        )
    )


def end_links(session, person_id):
    session.execute(
        update(PersonLink)
        .where(PersonLink.person_id == person_id, PersonLink.revoked_at.is_(None))
        .values(revoked_at=now())
    )


def mutate_person(session, principal, action, command, identifier):
    actor = principal.user_id
    digest = mutation_hash(action, identifier, command)

    def affected():
        return _using_books(session, identifier) if action != "create" else set()

    def work(books, revision):
        row = session.get(Person, identifier, populate_existing=True)
        if action == "create":
            if row is not None:
                raise ApiError("id_conflict", 409)
            count = session.scalar(
                select(func.count()).select_from(Person).where(Person.user_id == actor)
            )
            if count >= 500:
                raise ApiError("person_limit", 409)
            row = Person(id=identifier, user_id=actor, name="", created_at=now(), revision=0)
            session.add(row)
        elif row is None or row.user_id != actor:
            raise ApiError("not_found", 404)
        if action == "delete":
            if (
                session.scalar(
                    select(SyncEntity.id).where(SyncEntity.payer_person_id == identifier).limit(1)
                )
                is not None
                or session.scalar(
                    select(Favor.id)
                    .where(Favor.person_id == identifier, Favor.deleted.is_(False))
                    .limit(1)
                )
                is not None
            ):
                raise ApiError("person_in_use", 409)
            session.delete(row)
        else:
            changes = command.model_fields_set
            if "name" in changes:
                row.name = clean_name(command.name)
            if "archived" in changes:
                row.archived_at = (row.archived_at or now()) if command.archived else None
            if "linked_user_id" in changes:
                linked = command.linked_user_id
                if linked != row.linked_user_id:
                    if linked is not None and (
                        linked == actor or not share_book(session, actor, linked)
                    ):
                        raise ApiError("person_link_invalid", 422)
                    end_links(session, identifier)
                    row.linked_user_id = linked
            if row.archived_at is None and any(
                candidate.casefold() == row.name.casefold()
                for candidate in session.scalars(
                    select(Person.name).where(
                        Person.user_id == actor,
                        Person.id != identifier,
                        Person.archived_at.is_(None),
                    )
                )
            ):
                raise ApiError("person_name_in_use", 409)
        if action != "delete":
            row.revision = revision
        if action == "update" and "name" in command.model_fields_set:
            for book_id in sorted(books):
                session.get(Book, book_id).people_version += 1
        audit(session, actor, "person." + action, identifier)
        session.flush()
        from .schemas import PersonList

        return PersonList.model_validate(
            person_list(session, actor) | {"operation_id": command.operation_id}
        ).model_dump(mode="json")

    return private_change(session, principal, command, digest, work, affected=affected)


def profile_versions(book_ids):
    return (
        select(BookMembership.book_id, func.sum(User.profile_version).label("profile_version"))
        .join(User, User.id == BookMembership.user_id)
        .where(BookMembership.active.is_(True), BookMembership.book_id.in_(book_ids))
        .group_by(BookMembership.book_id)
    )


def read_people(session, principal, after):
    def read():
        assert_active_principal(session, principal, lock=False)
        book_rows = session.execute(
            select(Book.id, SyncScope.permission_version, Book.people_version)
            .join(SyncScope, SyncScope.id == Book.id)
            .join(BookMembership, BookMembership.book_id == Book.id)
            .where(
                BookMembership.user_id == principal.user_id,
                BookMembership.active.is_(True),
                Book.deleted.is_(False),
            )
            .order_by(Book.id)
        ).all()
        ids = [row.id for row in book_rows]
        versions = dict(session.execute(profile_versions(ids)).all())
        state = session.get(PersonState, principal.user_id)
        revision = str(state.revision if state else 0)
        version = content_hash(
            {
                "persons": revision,
                "books": [
                    [str(identifier), permission, people, int(versions.get(identifier, 0))]
                    for identifier, permission, people in book_rows
                ],
            }
        )
        if after == version:
            return {"version": version, "changed": False}
        members, persons, requests, departures = (defaultdict(list) for _ in range(4))
        for membership, user in session.execute(
            select(BookMembership, User)
            .join(User, User.id == BookMembership.user_id)
            .where(BookMembership.book_id.in_(ids))
            .order_by(BookMembership.user_id)
        ):
            active, closed = membership.active, user.erasure_started
            members[membership.book_id].append(
                {
                    "user_id": user.id,
                    "name": user_name(user) if active else None if closed else membership.left_name,
                    "username": user.username if active else None,
                    "avatar_version": user.avatar_version if active else None,
                    "state": "in" if active else "closed" if closed else "left",
                    "can_edit": active and membership.role != "viewer",
                    "open_edits": active and membership.open_edits,
                    "proxy_consent": membership.proxy_consent,
                    "proxy_until": membership.proxy_until,
                }
            )
        for book_id, person_id, name, user_id in session.execute(
            select(SyncEntity.scope_id, Person.id, Person.name, Person.user_id)
            .join(Person, Person.id == SyncEntity.payer_person_id)
            .where(SyncEntity.scope_id.in_(ids), SyncEntity.deleted.is_(False))
            .distinct()
            .order_by(SyncEntity.scope_id, Person.id)
        ):
            persons[book_id].append({"id": person_id, "name": name, "of_user_id": user_id})
        for row in session.scalars(
            select(BookRequest)
            .where(
                BookRequest.book_id.in_(ids),
                BookRequest.state == "open",
                BookRequest.expires_at > now(),
            )
            .order_by(BookRequest.created_at, BookRequest.id)
        ):
            requests[row.book_id].append(
                {
                    key: getattr(row, key)
                    for key in (
                        "id",
                        "kind",
                        "invite_id",
                        "subject_user_id",
                        "created_by",
                        "expires_at",
                    )
                }
            )
        for row in session.scalars(
            select(BookDeparture)
            .where(BookDeparture.book_id.in_(ids))
            .order_by(BookDeparture.started_at, BookDeparture.id)
        ):
            departures[row.book_id].append(
                {
                    key: getattr(row, key)
                    for key in ("id", "user_id", "state", "bill_count", "finished_at")
                }
            )
        return {
            "version": version,
            "changed": True,
            "persons_revision": revision,
            "books": [
                {
                    "book_id": identifier,
                    "members": members[identifier],
                    "persons": persons[identifier],
                    "requests": requests[identifier],
                    "departures": departures[identifier],
                }
                for identifier in ids
            ],
        }

    return run_transaction(session, read, repeatable=True)
