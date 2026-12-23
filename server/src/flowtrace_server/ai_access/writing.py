"""Carry out AI writes through the ordinary sync commands, record them, undo them.

Each item is one ledger transaction, and its log row commits with it. Repeating a
request with the same identifier and arguments returns what already happened.
"""

import json
from collections import Counter
from collections.abc import Callable
from copy import deepcopy
from dataclasses import dataclass, replace
from datetime import datetime, timedelta
from uuid import UUID, uuid4, uuid5

from sqlalchemy import delete, func, select, update
from sqlalchemy.orm import Session

from flowtrace_server.ai_access import drafting
from flowtrace_server.ai_access.drafting import DraftError
from flowtrace_server.ai_access.models import AiChange, AiChangeItem, AiKey
from flowtrace_server.ai_access.reading import _after, _book, _Names, _snapshot
from flowtrace_server.attachments.models import Attachment
from flowtrace_server.auth.dependencies import WRITE_PERMISSIONS, Principal
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.service import now
from flowtrace_server.books.models import Book
from flowtrace_server.books.permissions import authorize_scope
from flowtrace_server.domain.money import Money
from flowtrace_server.persistence.models import ServerState
from flowtrace_server.sync.canonical import content_hash
from flowtrace_server.sync.common import current_entity, visible_entity
from flowtrace_server.sync.input import parse_push_body
from flowtrace_server.sync.models import LedgerEntry, SyncEntity
from flowtrace_server.sync.projections import NONFINANCIAL_FIELDS, public_bill
from flowtrace_server.sync.schemas import MANAGEMENT_NEW_FIELDS, management_payload
from flowtrace_server.sync.writer import push_operations

UNDO_DAYS = 7
LOG_DAYS = 90
LABEL_LENGTH = 60
PREVIEWED_ITEMS = 5
DELETE_ORDER = {"bill": 0, "budget": 1, "category": 2, "tag": 2}


@dataclass(frozen=True)
class Draft:
    position: int
    scope_id: UUID
    entity_type: str
    action: str
    payload: dict
    entity_id: UUID | None = None  # None for a new record.
    revision: str = "0"


def _delete_rank(entity_type: str, payload: dict) -> tuple[int, bool]:
    """Receipts before the bills they settle, children before parents. Undo reverses it."""
    dependent = any(payload.get(key) for key in ("allocations", "parent_id", "group_id"))
    return DELETE_ORDER[entity_type], not dependent


def _label(entity_type: str, payload: dict) -> dict:
    """Enough for a person to recognize the item in the log."""
    if entity_type == "bill":
        note = payload.get("note", "").strip()
        return {
            "name": note.splitlines()[0][:LABEL_LENGTH] if note else "",
            "date": payload["business_date"],
            "type": payload["bill_type"],
            "amount": Money.from_json(payload["money"]).display(),
            "currency": payload["money"]["currency"],
        }
    if entity_type == "budget":
        return {"name": "", "date": payload["period_start"]}
    return {"name": payload["name"][:LABEL_LENGTH]}


def _before(session: Session, entity: SyncEntity | None) -> dict | None:
    if entity is None:
        return None
    result = {"payload": deepcopy(entity.payload)}
    if entity.payload.get("bill_type") == "balance_adjustment":
        result["movement_minor"] = str(
            session.scalar(
                select(func.sum(LedgerEntry.amount_minor)).where(LedgerEntry.bill_id == entity.id)
            )
        )
    return result


def _push(session: Session, principal: Principal, operations: list[dict], **callbacks) -> list:
    epoch = session.scalar(select(ServerState.sync_epoch))
    session.rollback()
    body = {
        "protocol_version": 1,
        "client_id": str(principal.client_id),
        "sync_epoch": str(epoch),
        "operations": operations,
    }
    validated = parse_push_body(json.dumps(body, ensure_ascii=False).encode())
    return push_operations(session, principal, validated, **callbacks)["results"]


def _operation(identifier: UUID, draft: Draft, entity_id: UUID) -> dict:
    return {
        "operation_id": str(identifier),
        "scope_id": str(draft.scope_id),
        "entity_type": draft.entity_type,
        "entity_id": str(entity_id),
        "action": draft.action,
        "base_revision": draft.revision,
        "depends_on": None,
        "payload": draft.payload,
    }


def perform(
    session: Session,
    principal: Principal,
    *,
    tool: str,
    request_id: str,
    arguments: dict,
    plan: Callable[[frozenset[int]], list[Draft]],
) -> dict:
    """``plan`` drafts every item not already done, or raises before anything is written."""
    digest = content_hash({"tool": tool, "arguments": arguments})

    def earlier():
        change = session.scalar(
            select(AiChange).where(
                AiChange.session_id == principal.session_id, AiChange.request_id == request_id
            )
        )
        if change is not None and change.request_hash != digest:
            raise DraftError("request_id_reused", 409)
        rows = (
            session.scalars(select(AiChangeItem).where(AiChangeItem.change_id == change.id))
            if change
            else ()
        )
        done = {
            row.position: {
                "index": row.position,
                "status": "applied",
                "id": str(row.entity_id),
                "revision": str(row.revision),
                "repeated": True,
            }
            for row in rows
        }
        return change and change.id, done, plan(frozenset(done))

    change_id, results, drafts = _snapshot(session, principal, earlier)
    writer = replace(principal, grant=replace(principal.grant, writing=True))
    # The digest keeps a corrected retry apart from the operation it replaces.
    base = f"{request_id}\n{digest}\n"
    change_id = change_id or uuid5(principal.session_id, base + "change")
    by_operation, operations, befores = {}, [], {}
    for draft in drafts:
        entity_id = draft.entity_id or uuid5(principal.session_id, f"{base}{draft.position} new")
        identifier = uuid5(principal.session_id, f"{base}{draft.position}")
        by_operation[str(identifier)] = (draft, entity_id)
        operations.append(_operation(identifier, draft, entity_id))

    def before_apply(operation, entity):
        befores[operation.operation_id] = _before(session, entity)

    def before_commit(operation, result):
        if result["status"] != "applied":
            return
        change = session.get(AiChange, change_id)
        if change is None:
            if session.scalar(
                select(AiChange.id).where(
                    AiChange.session_id == principal.session_id,
                    AiChange.request_id == request_id,
                )
            ):
                raise DraftError("request_id_reused", 409)
            session.add(
                AiChange(
                    id=change_id,
                    user_id=principal.user_id,
                    session_id=principal.session_id,
                    request_id=request_id,
                    request_hash=digest,
                    tool=tool,
                    created_at=now(),
                )
            )
            session.flush()
        draft, entity_id = by_operation[operation.operation_id]
        entity = current_entity(session, entity_id)
        before = befores[operation.operation_id]
        session.add(
            AiChangeItem(
                change_id=change_id,
                position=draft.position,
                scope_id=entity.scope_id,
                entity_type=draft.entity_type,
                entity_id=entity_id,
                action=draft.action,
                revision=entity.revision,
                after_hash=None if entity.deleted else content_hash(entity.payload),
                before=before,
                label=_label(
                    draft.entity_type, before["payload"] if entity.deleted else entity.payload
                ),
                restored_id=None,
                undone_at=None,
            )
        )
        session.flush()

    if operations:
        outcomes = _push(
            session, writer, operations, before_apply=before_apply, before_commit=before_commit
        )
        for operation, outcome in zip(operations, outcomes, strict=True):
            draft, entity_id = by_operation[operation["operation_id"]]
            results[draft.position] = (
                {
                    "index": draft.position,
                    "status": "applied",
                    "id": str(entity_id),
                    "revision": outcome["revision"],
                }
                if outcome["status"] == "applied"
                else {
                    "index": draft.position,
                    "status": "failed",
                    "error": {"code": outcome["error"]["code"]},
                }
            )
    ordered = [results[position] for position in sorted(results)]
    applied = any(item["status"] == "applied" for item in ordered)
    return {"change_id": str(change_id) if applied else None, "results": ordered}


def _each(items: list, done: frozenset[int], build: Callable[[int, object], Draft]) -> list[Draft]:
    drafts = []
    for position, item in enumerate(items):
        if position in done:
            continue
        try:
            drafts.append(build(position, item))
        except DraftError as error:
            error.detail = {"index": position, **error.detail}
            raise
        except ApiError as error:
            raise DraftError(error.code, error.status, index=position) from None
    return drafts


def _writable_book(session: Session, principal: Principal, book_id: UUID) -> Book:
    book = _book(session, principal, book_id)
    if authorize_scope(session, principal, book_id).role == "viewer":
        raise DraftError("book_read_only", 403)
    return book


def _existing(session, principal, entity_type: str, identifier: UUID, revision: str) -> SyncEntity:
    row = visible_entity(session, principal, identifier, entity_type)
    _writable_book(session, principal, row.scope_id)
    if str(row.revision) != revision:
        current = (
            _Names(session, principal, [row.scope_id]).describe(row)
            if entity_type == "bill"
            else {"id": str(row.id), "revision": str(row.revision)}
        )
        raise DraftError("revision_conflict", 409, current=current)
    return row


def create_bills(session, principal, *, request_id, book_id, bills, arguments) -> dict:
    def plan(done):
        book = _writable_book(session, principal, book_id)
        drafter = drafting.BillDrafter(session, principal)
        return _each(
            bills,
            done,
            lambda position, item: Draft(
                position, book.id, "bill", "create", drafter.create(book, item)
            ),
        )

    return perform(
        session,
        principal,
        tool="create_bills",
        request_id=request_id,
        arguments=arguments,
        plan=plan,
    )


def update_bills(session, principal, *, request_id, bills, arguments) -> dict:
    if len({item["bill_id"] for item in bills}) != len(bills):
        raise DraftError("duplicate_items")

    def plan(done):
        drafter = drafting.BillDrafter(session, principal)

        def build(position, item):
            given = dict(item)
            row = _existing(session, principal, "bill", given.pop("bill_id"), given.pop("revision"))
            if not given:
                raise DraftError("nothing_to_change")
            payload = drafter.update(session.get(Book, row.scope_id), row, given)
            return Draft(
                position, row.scope_id, "bill", "update", payload, row.id, str(row.revision)
            )

        # Saving a receipt advances its source bill, so other bills go first.
        return sorted(_each(bills, done, build), key=lambda d: bool(d.payload.get("allocations")))

    return perform(
        session,
        principal,
        tool="update_bills",
        request_id=request_id,
        arguments=arguments,
        plan=plan,
    )


def save(session, principal, *, entity_type, request_id, book_id, id, revision, given, arguments):
    """Create a category, tag or budget, or change the one with this identifier."""
    if (id is None) != (revision is None):
        raise DraftError("revision_required")

    def plan(done):
        def build(position, _):
            book = _writable_book(session, principal, book_id)
            row = id and _existing(session, principal, entity_type, id, revision)
            if row is not None and row.scope_id != book.id:
                raise ApiError("not_found", 404)
            if entity_type == "category":
                payload = drafting.category_payload(session, book, row, given)
            elif entity_type == "tag":
                payload = drafting.tag_payload(session, book, row, given)
            else:
                payload = drafting.budget_payload(book, row, given, _after)
            return Draft(
                position,
                book.id,
                entity_type,
                "update" if row else "create",
                payload,
                row and row.id,
                str(row.revision) if row else "0",
            )

        return _each([None], done, build)

    return perform(
        session,
        principal,
        tool=f"save_{entity_type}",
        request_id=request_id,
        arguments=arguments,
        plan=plan,
    )


def delete_items(session, principal, *, request_id, items, arguments) -> dict:
    if len({item["id"] for item in items}) != len(items):
        raise DraftError("duplicate_items")

    def plan(done):
        drafter = drafting.BillDrafter(session, principal)
        rows = {}

        def build(position, item):
            kind = item["type"]
            if not principal.grant.may_write(kind, "delete"):
                raise DraftError("permission_denied", 403)
            row = _existing(session, principal, kind, item["id"], item["revision"])
            if kind == "bill" and drafter.shares_money(row.payload):
                raise DraftError("shared_money")
            rows[position] = row
            return Draft(position, row.scope_id, kind, "delete", {}, row.id, str(row.revision))

        drafts = _each(items, done, build)
        # Each receipt deleted first advances the revision of the bills it settled.
        settled = Counter(
            source
            for row in rows.values()
            for source in {item["source_bill_id"] for item in row.payload.get("allocations", [])}
        )
        drafts = [
            replace(draft, revision=str(int(draft.revision) + settled[str(draft.entity_id)]))
            for draft in drafts
        ]
        return sorted(
            drafts,
            key=lambda draft: (
                _delete_rank(draft.entity_type, rows[draft.position].payload),
                draft.position,
            ),
        )

    return perform(
        session,
        principal,
        tool="delete_items",
        request_id=request_id,
        arguments=arguments,
        plan=plan,
    )


def _visible_changes(principal: Principal):
    query = select(AiChange).where(
        AiChange.user_id == principal.user_id,
        AiChange.created_at > now() - timedelta(days=LOG_DAYS),
    )
    # A key sees and undoes only its own work; the user sees that of every key.
    if principal.grant is not None:
        query = query.where(AiChange.session_id == principal.session_id)
    return query


def _described(change: AiChange, items: list[AiChangeItem], key_name: str, limit: int) -> dict:
    undone = sum(item.undone_at is not None for item in items)
    deadline = change.created_at + timedelta(days=UNDO_DAYS)
    return {
        "id": change.id,
        "key_id": change.session_id,
        "key_name": key_name,
        "tool": change.tool,
        "created_at": change.created_at,
        "undo_until": deadline,
        "can_undo": undone < len(items) and now() < deadline,
        "item_count": len(items),
        "undone_count": undone,
        "items": [
            {
                "index": item.position,
                "type": item.entity_type,
                "action": item.action,
                "id": item.restored_id or item.entity_id,
                "book_id": item.scope_id,
                "label": item.label,
                "undone": item.undone_at is not None,
            }
            for item in items[:limit]
        ],
    }


def list_changes(session: Session, principal: Principal, *, offset: int, limit: int) -> dict:
    def read():
        found = list(
            session.scalars(
                _visible_changes(principal)
                .order_by(AiChange.created_at.desc(), AiChange.id)
                .offset(offset)
                .limit(limit + 1)
            )
        )
        items: dict[UUID, list[AiChangeItem]] = {change.id: [] for change in found[:limit]}
        for item in session.scalars(
            select(AiChangeItem)
            .where(AiChangeItem.change_id.in_(items))
            .order_by(AiChangeItem.change_id, AiChangeItem.position)
        ):
            items[item.change_id].append(item)
        names = dict(
            session.execute(
                select(AiKey.session_id, AiKey.name).where(AiKey.user_id == principal.user_id)
            ).all()
        )
        return {
            "changes": [
                _described(change, items[change.id], names[change.session_id], PREVIEWED_ITEMS)
                for change in found[:limit]
            ],
            "next_offset": offset + limit if len(found) > limit else None,
        }

    return _snapshot(session, principal, read)


def get_change(session: Session, principal: Principal, change_id: UUID) -> dict:
    def read():
        change = session.scalar(_visible_changes(principal).where(AiChange.id == change_id))
        if change is None:
            raise ApiError("not_found", 404)
        items = list(
            session.scalars(
                select(AiChangeItem)
                .where(AiChangeItem.change_id == change_id)
                .order_by(AiChangeItem.position)
            )
        )
        return _described(change, items, session.get(AiKey, change.session_id).name, len(items))

    return _snapshot(session, principal, read)


def _references(value) -> set[str]:
    """Every identifier-shaped string inside a payload."""
    if isinstance(value, dict):
        return set().union(*map(_references, value.values()))
    if isinstance(value, list):
        return set().union(*map(_references, value))
    if isinstance(value, str) and len(value) == 36:
        try:
            return {str(UUID(value))}
        except ValueError:
            pass
    return set()


def _substitute(value, mapping: dict[str, str]):
    if isinstance(value, dict):
        # A note is text, even when it happens to look like an identifier.
        return {
            key: item if key in {"note", "name"} else _substitute(item, mapping)
            for key, item in value.items()
        }
    if isinstance(value, list):
        return [_substitute(item, mapping) for item in value]
    return mapping.get(value, value) if isinstance(value, str) else value


def _restored(session: Session, user_id: UUID, identifiers: set[str]) -> dict[str, str]:
    """Where records deleted by an AI went when they were brought back."""
    result, wanted = {}, set(identifiers)
    while wanted:
        found = {
            str(old): str(new)
            for old, new in session.execute(
                select(AiChangeItem.entity_id, AiChangeItem.restored_id)
                .join(AiChange, AiChange.id == AiChangeItem.change_id)
                .where(
                    AiChange.user_id == user_id,
                    AiChangeItem.entity_id.in_(map(UUID, wanted)),
                    AiChangeItem.restored_id.is_not(None),
                )
            )
        }
        result |= found
        wanted = set(found.values()) - result.keys()
    # Follow a record that was deleted and restored more than once.
    for old, new in result.items():
        while new in result:
            new = result[new]
        result[old] = new
    return result


def _undo_draft(session, principal, item: AiChangeItem) -> tuple[Draft, dict, int]:
    """The inverse of one item, its extra writer arguments and how many images are gone."""
    identifiers = {str(item.entity_id)} | _references((item.before or {}).get("payload"))
    mapping = _restored(session, principal.user_id, identifiers)
    payload = _substitute((item.before or {}).get("payload"), mapping)
    extra, lost = {}, 0
    if item.action != "delete":
        identifier = UUID(mapping.get(str(item.entity_id), str(item.entity_id)))
        try:
            row = visible_entity(session, principal, identifier, item.entity_type)
        except ApiError:
            raise DraftError("changed_since", 409) from None
        # Compare content, not revisions: a refund elsewhere also advances the
        # revision without anyone having edited this record.
        if content_hash(row.payload) != item.after_hash:
            raise DraftError("changed_since", 409)
        action = "delete" if item.action == "create" else "update"
        if action == "update":
            payload = _reverted(session, principal, row, payload)
        draft = Draft(
            item.position,
            row.scope_id,
            item.entity_type,
            action,
            {} if action == "delete" else payload,
            row.id,
            str(row.revision),
        )
        return draft, extra, lost
    if images := payload.get("attachment_ids"):
        ready = set(
            session.scalars(
                select(Attachment.id).where(
                    Attachment.id.in_(map(UUID, images)),
                    Attachment.scope_id == item.scope_id,
                    Attachment.status == "ready",
                )
            )
        )
        payload["attachment_ids"] = [value for value in images if UUID(value) in ready]
        lost = len(images) - len(ready)
    if "movement_minor" in item.before:
        extra["movement"] = int(item.before["movement_minor"])
    return (
        Draft(item.position, item.scope_id, item.entity_type, "create", payload),
        extra,
        lost,
    )


def _reverted(session: Session, principal: Principal, row: SyncEntity, payload: dict) -> dict:
    """The full update that brings a record back to ``payload``.

    Commands keep an omitted optional field, so what was absent is stated here.
    """
    if row.entity_type in MANAGEMENT_NEW_FIELDS:
        payload = management_payload(row.entity_type, payload)
        return (
            payload | {"glyph": payload.get("glyph")} if row.entity_type == "category" else payload
        )
    if row.entity_type != "bill":
        return payload
    if row.payload.get("reimbursement_tracking") is not None:
        payload.setdefault("reimbursement_tracking", False)
    if drafting.BillDrafter(session, principal).shares_money(row.payload):
        current = public_bill(session, row)["payload"]
        kept = {key: payload[key] for key in NONFINANCIAL_FIELDS if key in payload}
        return {**current, **kept, "preserve_hidden_financial_links": True}
    return payload


def undo_change(session: Session, principal: Principal, change_id: UUID) -> dict:
    """Reverse one request, last item first. Items edited since then stay as they are."""

    def read():
        change = session.scalar(_visible_changes(principal).where(AiChange.id == change_id))
        if change is None:
            raise ApiError("not_found", 404)
        if change.created_at <= now() - timedelta(days=UNDO_DAYS):
            raise DraftError("undo_expired", 409)
        items = session.scalars(select(AiChangeItem).where(AiChangeItem.change_id == change_id))
        ordered = sorted(
            items,
            key=lambda item: (
                _delete_rank(item.entity_type, item.before["payload"])
                if item.action == "delete"
                else (0, False),
                item.position,
            ),
            reverse=True,
        )
        return [item.position for item in ordered]

    positions = _snapshot(session, principal, read)
    writer = principal
    if principal.grant is not None:
        # Taking back its own new record does not require the delete permission.
        writer = replace(
            principal,
            grant=replace(
                principal.grant,
                writing=True,
                permissions=principal.grant.permissions | {"delete"},
            ),
        )
    results = [_undo_item(session, principal, writer, change_id, value) for value in positions]
    return {
        "change_id": str(change_id),
        "undone": all(item["status"] == "undone" for item in results),
        "results": sorted(results, key=lambda item: item["index"]),
    }


def _undo_item(session, principal, writer, change_id: UUID, position: int) -> dict:
    key = (change_id, position)

    def read():
        item = session.get(AiChangeItem, key)
        if item.undone_at is not None:
            return None
        if (
            writer.grant is not None
            and WRITE_PERMISSIONS[item.entity_type] not in writer.grant.permissions
        ):
            raise DraftError("permission_denied", 403)
        return _undo_draft(session, writer, item)

    try:
        planned = _snapshot(session, principal, read)
        if planned is None:
            return {"index": position, "status": "undone"}
        draft, extra, lost = planned
        restoring = draft.entity_id is None
        # Fixed, so two people undoing at once cannot bring a record back twice.
        entity_id = draft.entity_id or uuid5(change_id, f"restore {position}")
        operation = _operation(uuid4(), draft, entity_id)

        def before_commit(_, result):
            if result["status"] == "applied":
                item = session.get(AiChangeItem, key, populate_existing=True)
                item.undone_at = now()
                item.restored_id = entity_id if restoring else None
                session.flush()

        outcome = _push(
            session,
            writer,
            [operation],
            before_commit=before_commit,
            historical_adjustments={operation["operation_id"]: extra["movement"]}
            if "movement" in extra
            else None,
        )[0]
    except ApiError as error:
        return {"index": position, "status": "skipped", "error": {"code": error.code}}
    if outcome["status"] != "applied":
        code = outcome["error"]["code"]
        code = "changed_since" if code == "revision_conflict" else code
        return {"index": position, "status": "skipped", "error": {"code": code}}
    return {"index": position, "status": "undone"} | ({"lost_images": lost} if lost else {})


def purge(session: Session, stamp: datetime | None = None) -> None:
    """Drop old content after the undo period and old entries after the log period."""
    stamp = stamp or now()
    old = select(AiChange.id).where(AiChange.created_at <= stamp - timedelta(days=UNDO_DAYS))
    session.execute(
        update(AiChangeItem)
        .where(AiChangeItem.change_id.in_(old), AiChangeItem.before.is_not(None))
        .values(before=None)
    )
    session.execute(delete(AiChange).where(AiChange.created_at <= stamp - timedelta(days=LOG_DAYS)))
