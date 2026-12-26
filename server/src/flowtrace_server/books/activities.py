"""What happened in a shared book. Written with the change itself, under its book lock."""

from copy import deepcopy
from json import dumps
from uuid import UUID

from sqlalchemy import func, select, text

from flowtrace_server.auth.service import now
from flowtrace_server.people.models import BookActivity
from flowtrace_server.sync.models import SyncEntity

from .models import BookMembership, SyncScope

NOTE_LENGTH = 120
NAME_LENGTH = 40
MAX_BYTES = 3800
# What a reader understands, by the fields of a bill that make it up.
BILL_PARTS = {
    "money": (
        "money",
        "target_money",
        "gross_amount_minor",
        "discount_minor",
        "fee",
        "transfer_fx",
    ),
    "type": ("bill_type",),
    "date": ("business_date", "occurred_at"),
    "category": ("category_id",),
    "tags": ("tag_ids",),
    "note": ("note",),
    "images": ("attachment_ids",),
    "flags": ("flags", "reporting"),
    "links": ("allocations", "reimbursement_tracking"),
    "account": ("account_id", "from_account_id", "to_account_id"),
}


def is_shared(session, book_id):
    return (
        session.scalar(
            select(func.count())
            .select_from(BookMembership)
            .where(BookMembership.book_id == book_id, BookMembership.active.is_(True))
        )
        > 1
    )


def record(session, book_id, actor_id, kind, *, entity_id=None, data=None):
    """The caller holds the book scope and decided that the book is shared."""
    seq = (
        session.scalar(select(func.max(BookActivity.seq)).where(BookActivity.book_id == book_id))
        or 0
    ) + 1
    data = data or {}
    if len(dumps(data, ensure_ascii=False).encode()) > MAX_BYTES:
        data = {key: data[key] for key in ("type", "money", "date") if key in data}
    session.add(
        BookActivity(
            book_id=book_id,
            seq=seq,
            created_at=now(),
            actor_id=actor_id,
            kind=kind,
            entity_id=entity_id,
            data=data,
        )
    )
    session.flush()


def record_if_shared(session, book_id, actor_id, kind, **details):
    if is_shared(session, book_id):
        record(session, book_id, actor_id, kind, **details)


def capture(session, entity):
    """What everyone could see of a record before a command, detached from the session."""
    if entity is None or not is_shared(session, entity.scope_id):
        return None
    return _seen(session, entity)


def _seen(session, entity):
    from flowtrace_server.sync.attribution import payer_value
    from flowtrace_server.sync.projections import public_bill

    if entity.entity_type != "bill":
        return {"payload": deepcopy(entity.payload)}
    return {
        # Which private account paid stays with its owner, so it is not compared here.
        "payload": public_bill(session, entity)["payload"],
        "payer": payer_value(entity),
        "confirmed": bool(entity.payer_confirmed),
        "scope_id": entity.scope_id,
    }


def _name(session, identifier):
    row = session.get(SyncEntity, UUID(identifier)) if identifier else None
    name = row.payload.get("name") if row is not None else None
    return name[:NAME_LENGTH] if name else None


def describe_bill(session, payload, payer):
    data = {
        "type": payload["bill_type"],
        "money": payload["money"],
        "date": payload["business_date"],
    }
    if payload.get("note"):
        data["note"] = payload["note"][:NOTE_LENGTH]
    if category := _name(session, payload.get("category_id")):
        data["category"] = category
    if payer is not None:
        data["payer"] = payer
    return data


def _bill_changes(session, before, after):
    old, payload, payer = before["payload"], after["payload"], after["payer"]
    changed = []
    for part, fields in BILL_PARTS.items():
        if all(old.get(field) == payload.get(field) for field in fields):
            continue
        change = {"part": part}
        if part == "money" and old["money"] != payload["money"]:
            change |= {"from": old["money"], "to": payload["money"]}
        elif part == "date" and old["business_date"] != payload["business_date"]:
            change |= {"from": old["business_date"], "to": payload["business_date"]}
        elif part == "category":
            change |= {
                "from": _name(session, old.get("category_id")),
                "to": _name(session, payload.get("category_id")),
            }
        elif part == "note":
            change |= {
                "from": (old.get("note") or "")[:NOTE_LENGTH],
                "to": (payload.get("note") or "")[:NOTE_LENGTH],
            }
        changed.append(change)
    if before["payer"] != payer:
        changed.append({"part": "payer", "from": before["payer"], "to": payer})
    elif payer is not None and after["confirmed"] and not before["confirmed"]:
        changed.append({"part": "confirmed"})
    return changed


def record_command(session, principal, operation, before, entity):
    """Describe one accepted sync command to everyone in the book it touched."""
    from flowtrace_server.sync.attribution import payer_value

    kind = operation.entity_type
    actor = principal.user_id
    extra = {"ai": True} if principal.purpose == "mcp" else {}
    if kind == "bill" and operation.move is not None:
        if before is not None:
            data = describe_bill(session, before["payload"], before["payer"]) | extra
            record(
                session,
                before["scope_id"],
                actor,
                "bill.moved_out",
                entity_id=entity.id,
                data=data,
            )
        data = describe_bill(session, entity.payload, payer_value(entity)) | extra
        record_if_shared(
            session, entity.scope_id, actor, "bill.moved_in", entity_id=entity.id, data=data
        )
        return
    scope = session.get(SyncScope, entity.scope_id)
    if scope.kind != "book" or not is_shared(session, scope.id):
        return
    verb = {"create": "added", "update": "changed", "delete": "deleted"}[operation.action]
    if kind == "bill":
        data = describe_bill(session, entity.payload, payer_value(entity))
        if verb == "changed":
            changes = _bill_changes(session, before, _seen(session, entity))
            if not changes:
                return
            data["changes"] = changes
    else:
        data = {"name": (entity.payload.get("name") or "")[:NAME_LENGTH]}
        if kind == "budget":
            data["date"] = entity.payload.get("period_start")
        if verb == "changed":
            old = before["payload"]
            if old == entity.payload:
                return
            if old.get("name") != entity.payload.get("name"):
                data["was"] = (old.get("name") or "")[:NAME_LENGTH]
    record(session, scope.id, actor, f"{kind}.{verb}", entity_id=entity.id, data=data | extra)


def record_import(session, principal, counts, *, undone=False):
    """One line for a whole batch, however many bills it holds."""
    extra = {"ai": True} if principal.purpose == "mcp" else {}
    for book_id, count in sorted(counts.items()):
        record_if_shared(
            session,
            book_id,
            principal.user_id,
            "import.undone" if undone else "import.added",
            data={"count": count} | extra,
        )


def forget_bills(session, book_id, bill_ids):
    """Bills that leave the book take their story along; the lines stay, empty."""
    session.execute(
        text(
            "UPDATE book_activities SET data = '{}'::jsonb "
            "WHERE book_id = :book AND entity_id = ANY(:bills) AND kind LIKE 'bill.%'"
        ),
        {"book": book_id, "bills": list(bill_ids)},
    )
