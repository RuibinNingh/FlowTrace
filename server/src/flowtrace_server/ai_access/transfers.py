"""Bring bills in from another source once, and hand out whole pages of them.

An import is one transaction through the ordinary import service, so it can only
be undone as a whole. It may hold nothing but bills of the chosen book.
"""

from uuid import UUID, uuid4, uuid5

from sqlalchemy import select
from sqlalchemy.orm import Session

from flowtrace_server.ai_access.drafting import BillDrafter, Catalog, DraftError
from flowtrace_server.ai_access.reading import _after, _book, _Names, _snapshot
from flowtrace_server.ai_access.writing import Request, each, writable_book, writer
from flowtrace_server.auth.dependencies import Principal
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.imports.models import ImportItem
from flowtrace_server.imports.schemas import ImportRequest
from flowtrace_server.imports.service import apply_import, preview_import
from flowtrace_server.persistence.models import ServerState
from flowtrace_server.sync.models import SyncEntity

EXPORT_PAGE = 1000
COLUMNS = (
    "id",
    "date",
    "occurred_at",
    "type",
    "amount",
    "currency",
    "category",
    "tags",
    "note",
    "accounts",
    "received_amount",
    "received_currency",
    "fee",
    "fee_currency",
    "original_amount",
    "exchange_rate",
    "image_count",
    "exclude_from_statistics",
    "exclude_from_budget",
)


def _plan(session, principal, book_id: UUID, bills: list[dict]) -> list[dict]:
    book = writable_book(session, principal, book_id)
    drafter, catalog = BillDrafter(session, principal), Catalog(session, book)

    def build(_, item):
        if item.get("paid_by") is not None:
            raise DraftError("import_payer_not_in_document")
        given = {k: v for k, v in item.items() if k not in {"source_id", "category", "tags"}}
        kind = "income" if item["type"] == "income" else "expense"
        if item.get("category") is not None:
            given["category_id"] = catalog.category_named(kind, item["category"])
        if item.get("tags") is not None:
            given["tag_ids"] = catalog.tags_named(item["tags"])
        return drafter.create(book, given) | {"source": "import"}

    return each(bills, frozenset(), build)


def import_bills(
    session: Session,
    principal: Principal,
    *,
    request_id: str,
    book_id: UUID,
    source: str,
    preview: bool,
    bills: list[dict],
    arguments: dict,
) -> dict:
    request = Request(session, principal, "import_bills", request_id, arguments)
    # Shown as the origin in the app's import history.
    namespace = f"AI · {source.strip()}"
    keys = [uuid5(principal.user_id, f"{namespace}\n{item['source_id']}") for item in bills]
    if len(set(keys)) != len(keys):
        raise DraftError("duplicate_items")
    batch_id = request.identifier("import")

    def read():
        request.load()
        if request.done:
            return session.scalar(select(ServerState.sync_epoch)), None
        payloads = _plan(session, principal, book_id, bills)
        return session.scalar(select(ServerState.sync_epoch)), payloads

    epoch, payloads = _snapshot(session, principal, read)
    if payloads is None:
        return _repeated(session, principal, request, namespace, batch_id, keys)

    def document(positions):
        return ImportRequest.model_validate(
            {
                "batch_id": str(batch_id),
                "client_id": str(principal.client_id),
                "sync_epoch": str(epoch),
                "document": {
                    "format": "flowtrace-data-v1",
                    "source_namespace": namespace,
                    "rows": [
                        {
                            "source_id": str(keys[position]),
                            "entity_type": "bill",
                            "scope_id": str(book_id),
                            "payload": payloads[position],
                        }
                        for position in positions
                    ],
                },
            }
        )

    acting = writer(principal)
    rows = preview_import(session, acting, document(range(len(bills))))["rows"]
    for position, row in enumerate(rows):
        if row["status"] == "source_conflict":
            raise DraftError("import_source_conflict", 409, index=position)
    new = [position for position, row in enumerate(rows) if row["status"] == "new"]
    results = {
        position: {"index": position, "status": "already_imported", "id": row["entity_id"]}
        | ({"changed_since": True} if row["status"] == "source_modified" else {})
        for position, row in enumerate(rows)
        if row["status"] != "new"
    }
    if not new:
        return request.answer(results) | {"preview": preview}
    # Bills left out above no longer hide a mistake in the ones to be saved.
    checked = preview_import(session, acting, document(new))
    if not checked["can_apply"]:
        if not checked["errors"]:  # Someone changed these bills between the two checks.
            raise DraftError("import_source_modified", 409)
        error = checked["errors"][0]
        raise DraftError(error["code"], index=new[error["row"] - 1])
    for position, row in zip(new, checked["rows"], strict=True):
        results[position] = (
            {"index": position, "status": "ready"}
            if preview
            else {"index": position, "status": "applied", "id": row["entity_id"]}
        ) | ({"possible_duplicate": True} if row["warning"] else {})
    if preview:
        return request.answer(results) | {"preview": True}

    def before_commit(result):
        request.log(
            position=0,
            scope_id=book_id,
            entity_type="import",
            entity_id=batch_id,
            action="create",
            revision=0,
            after_hash=None,
            before=None,
            label={"name": source.strip(), "count": len(result["created"])},
        )

    apply_import(session, acting, document(new), before_commit=before_commit)
    return request.answer(results) | {"preview": False}


def _repeated(session, principal, request, namespace, batch_id, keys) -> dict:
    """The first answer again, from what the import kept."""

    def read():
        return {
            item.source_id: item
            for item in session.scalars(
                select(ImportItem)
                .where(
                    ImportItem.user_id == principal.user_id,
                    ImportItem.source_namespace == namespace,
                    ImportItem.source_id.in_(keys),
                )
                .order_by(ImportItem.batch_id == batch_id)  # This import's own rows win.
            )
        }

    items = _snapshot(session, principal, read)
    return request.answer(
        {
            position: {
                "index": position,
                "status": "applied" if items[key].batch_id == batch_id else "already_imported",
                "id": str(items[key].entity_id),
                "repeated": True,
            }
            for position, key in enumerate(keys)
            if key in items
        }
    ) | {"preview": False}


def export_bills(
    session: Session,
    principal: Principal,
    *,
    book_id: UUID,
    from_date: str | None,
    to_date: str | None,
    offset: int,
) -> dict:
    """One page of rows, oldest first. Every page leaves an entry in the log."""
    end = _after(to_date) if to_date else None
    if from_date:
        _after(from_date)
        if end and from_date >= end:
            raise ApiError("date_invalid", 422)

    # Not read-only: the page and its log entry belong to one transaction.
    def read():
        book = _book(session, principal, book_id)
        day = SyncEntity.payload["business_date"].astext
        query = select(SyncEntity).where(
            SyncEntity.scope_id == book_id,
            SyncEntity.entity_type == "bill",
            SyncEntity.deleted.is_(False),
        )
        if from_date:
            query = query.where(day >= from_date)
        if end:
            query = query.where(day < end)
        found = list(
            session.scalars(
                query.order_by(day, SyncEntity.id).offset(offset).limit(EXPORT_PAGE + 1)
            )
        )
        page = found[:EXPORT_PAGE]
        names = _Names(session, principal, [book_id])
        request = Request(session, principal, "export_bills", str(uuid4()), {})
        request.log(
            position=0,
            scope_id=book_id,
            entity_type="export",
            entity_id=book_id,
            action="create",
            revision=0,
            after_hash=None,
            before=None,
            label={"name": book.name, "count": len(page)},
        )
        return {
            "book_id": str(book_id),
            "columns": list(COLUMNS),
            "rows": [_row(names, row) for row in page],
            "next_offset": offset + EXPORT_PAGE if len(found) > EXPORT_PAGE else None,
        }

    return _snapshot(session, principal, read)


def _row(names: _Names, row: SyncEntity) -> list:
    bill = names.describe(row)
    received, fee = bill["target_money"] or {}, bill["fee"] or {}
    values = {
        **bill,
        "amount": bill["money"]["amount"],
        "currency": bill["money"]["currency"],
        "category": bill["category"] and bill["category"]["name"],
        "tags": [tag["name"] for tag in bill["tags"]],
        # A linked account this key may not name stays unnamed.
        "accounts": [item.get("name") for item in bill["accounts"]],
        "received_amount": received.get("amount"),
        "received_currency": received.get("currency"),
        "fee": fee.get("amount"),
        "fee_currency": fee.get("currency"),
    }
    return [values.get(column) for column in COLUMNS]
