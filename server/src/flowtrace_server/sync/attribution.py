"""Persistence and serialization for bill attribution, independent of money postings."""

from datetime import datetime
from uuid import UUID

from sqlalchemy import select

from flowtrace_server.admin.service import audit
from flowtrace_server.auth.service import now
from flowtrace_server.books.models import Book, BookMembership, SyncScope
from flowtrace_server.domain.attribution import NOTE_FIELDS, PAYER_BILL_TYPES, allowed
from flowtrace_server.people.models import Person

from .common import CommandRejected
from .models import SyncEntity


def account_scopes(session, payload):
    from .projections import account_links

    scopes = []
    for identifier in set(account_links(payload).values()):
        account = session.get(SyncEntity, identifier)
        if account is not None and account.entity_type == "account":
            scope = session.get(SyncScope, account.scope_id)
            if scope is not None:
                scopes.append(scope)
    return scopes


def bill_members(session, book_id):
    return list(
        session.scalars(
            select(BookMembership).where(
                BookMembership.book_id == book_id, BookMembership.active.is_(True)
            )
        )
    )


def rights(session, entity, *, members=None):
    scope_keys = account_scopes(session, entity.payload)
    if members is None:
        members = bill_members(session, entity.scope_id)
    return allowed(
        private_owners={scope.owner_user_id for scope in scope_keys if scope.kind == "user"},
        payer=entity.payer_user_id,
        payer_confirmed=entity.payer_confirmed,
        recorded_by=entity.recorded_by_user_id,
        members={
            member.user_id: member.open_edits for member in members if member.role != "viewer"
        },
        single_member=len(members) == 1,
    )


def require_part(session, entity, user_id, part: str) -> None:
    if not rights(session, entity).permits(user_id, part):
        raise CommandRejected("bill_not_yours", 403, part=part)


def payer_value(entity):
    kind = entity.payer_kind
    if kind is None:
        return None
    if kind == "member":
        return {"kind": kind, "user_id": str(entity.payer_user_id)}
    if kind == "person":
        return {"kind": kind, "person_id": str(entity.payer_person_id)}
    return {"kind": kind}


def payer_facts(entity):
    return {
        "payer": payer_value(entity),
        "confirmed": bool(entity.payer_confirmed),
        "set_at": entity.payer_set_at.isoformat() if entity.payer_set_at else None,
    }


def restore_payer(session, entity, facts, actor):
    payer = facts["payer"]
    if payer is not None:
        if (
            payer["kind"] == "member"
            and session.get(BookMembership, (entity.scope_id, UUID(payer["user_id"]))) is None
        ):
            raise CommandRejected("payer.invalid")
        if payer["kind"] == "person" and payer != payer_value(entity):
            person = session.get(Person, UUID(payer["person_id"]))
            if person is None or person.user_id != actor:
                raise CommandRejected("payer.invalid")
    set_payer(entity, payer, facts["confirmed"], now())
    entity.payer_set_at = datetime.fromisoformat(facts["set_at"]) if facts["set_at"] else None


def changed_parts(entity, payload, payer):
    if payload is None:
        return {"money"}
    changed = {
        key
        for key in entity.payload.keys() | payload.keys()
        if entity.payload.get(key) != payload.get(key)
    }
    # An omitted legacy default does not alter financial meaning.
    if "reimbursement_tracking" in changed and not (
        entity.payload.get("reimbursement_tracking") or payload.get("reimbursement_tracking")
    ):
        changed.remove("reimbursement_tracking")
    parts = set()
    if changed & NOTE_FIELDS:
        parts.add("notes")
    if changed - NOTE_FIELDS or (payer is not None and payer != payer_value(entity)):
        parts.add("money")
    return parts


def set_payer(entity, payer, confirmed, stamp):
    if payer != payer_value(entity):
        entity.payer_kind = payer["kind"] if payer is not None else None
        entity.payer_user_id = (
            UUID(payer["user_id"]) if payer and payer["kind"] == "member" else None
        )
        entity.payer_person_id = (
            UUID(payer["person_id"]) if payer and payer["kind"] == "person" else None
        )
        entity.payer_set_at = stamp if payer is not None else None
    entity.payer_confirmed = confirmed


def write_attribution(
    session, principal, entity, payload, provided, *, creating, parts, restore=None
):
    actor = principal.user_id
    stamp = now()
    previous = payer_value(entity)
    confirmed = entity.payer_confirmed or False
    payer = previous
    if payload is not None:
        scopes = account_scopes(session, payload)
        owners = {scope.owner_user_id for scope in scopes if scope.kind == "user"}
        owner = next(iter(owners)) if len(owners) == 1 else None
        if payload["bill_type"] not in PAYER_BILL_TYPES:
            if provided is not None:
                raise CommandRejected("payer.not_allowed")
            payer, confirmed = None, False
        elif owner is not None:
            payer = {"kind": "member", "user_id": str(owner)}
            if provided is not None and provided != payer:
                raise CommandRejected("payer.account_mismatch")
            confirmed = True
        elif provided is not None:
            payer = provided
            if payer["kind"] == "member":
                if session.get(BookMembership, (entity.scope_id, UUID(payer["user_id"]))) is None:
                    raise CommandRejected("payer.invalid")
            elif payer["kind"] == "person":
                person = session.get(Person, UUID(payer["person_id"]))
                if person is None or (person.user_id != actor and payer != previous):
                    raise CommandRejected("payer.invalid")
            if payer != previous:
                confirmed = payer == {"kind": "member", "user_id": str(actor)}
        elif creating:
            members = bill_members(session, entity.scope_id)
            if len(members) == 1 and members[0].user_id == actor:
                payer, confirmed = {"kind": "member", "user_id": str(actor)}, True
        waiting_on_actor = (
            previous == {"kind": "member", "user_id": str(actor)} and not entity.payer_confirmed
        )
        if not creating and waiting_on_actor:
            if principal.purpose == "mcp" and (provided is not None or confirmed):
                raise CommandRejected("session_purpose_invalid", 403)
            if principal.purpose != "mcp" and payer == previous:
                confirmed = True
    old_person = entity.payer_person_id
    set_payer(entity, payer, confirmed, stamp)
    if restore is not None and payload is not None and payload["bill_type"] in PAYER_BILL_TYPES:
        if owner is None or (restore["payer"] == payer and restore["confirmed"]):
            restore_payer(session, entity, restore, actor)
            payer = payer_value(entity)
    if creating:
        entity.recorded_by_user_id = actor
    else:
        entity.edited_by_user_id = actor
        entity.edited_at = stamp
        if "money" in parts:
            entity.money_edited_at = stamp
    if old_person != entity.payer_person_id or (payload is None and old_person is not None):
        session.get(Book, entity.scope_id).people_version += 1
    if previous != payer:
        audit(session, actor, "bill.payer_set", entity.id)


def attribution(entity):
    result = {}
    payer = payer_value(entity)
    if payer is not None:
        result.update(payer=payer, payer_confirmed=entity.payer_confirmed)
        if entity.payer_set_at is not None:
            result["payer_set_at"] = entity.payer_set_at.isoformat()
    if entity.recorded_by_user_id is not None:
        result.update(
            recorded_by=str(entity.recorded_by_user_id), recorded_at=entity.created_at.isoformat()
        )
    if entity.edited_by_user_id is not None and entity.edited_at is not None:
        result.update(
            edited_by=str(entity.edited_by_user_id), edited_at=entity.edited_at.isoformat()
        )
    if entity.money_edited_at is not None:
        result["money_edited_at"] = entity.money_edited_at.isoformat()
    return result
