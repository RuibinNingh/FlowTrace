"""Private, read-only import history. A cursor never substitutes for a grant."""

from pydantic import Field
from sqlalchemy import and_, func, or_, select

from flowtrace_server.auth.errors import ApiError
from flowtrace_server.books.models import Book, BookMembership, SyncScope
from flowtrace_server.sync.common import run_transaction
from flowtrace_server.sync.schemas import ClosedModel, Identifier, Instant

from .http_schemas import ImportFileFormat
from .models import ImportBatch
from .service import _history_cursor, _read_history_cursor
from .staging import TERMINAL_STATES, _current, _now
from .staging_models import ImportStage
from .staging_schemas import StageStatus


class HistoryEntry(ClosedModel):
    batch_id: Identifier
    stage_id: Identifier | None
    file_name: str | None = Field(max_length=255)
    format: ImportFileFormat | None
    source_namespace: str = Field(min_length=1, max_length=80)
    created_at: Instant
    status: StageStatus
    row_count: int = Field(ge=0)
    created_count: int = Field(ge=0)
    duplicate_count: int = Field(ge=0)
    kept_categories: int = Field(ge=0)
    can_undo: bool


class HistoryPage(ClosedModel):
    batches: list[HistoryEntry] = Field(max_length=100)
    limit: int = Field(ge=1, le=100)
    has_more: bool
    next_cursor: str | None = Field(max_length=256)


def _grants(session, user):
    # Match authorize_scope without fetching any financial records or issuing a
    # query per imported book. User scopes are private, books require membership.
    allowed, writable = {str(user)}, {str(user)}
    for identifier, role in session.execute(
        select(SyncScope.id, BookMembership.role)
        .join(Book, Book.id == SyncScope.book_id)
        .join(BookMembership, BookMembership.book_id == Book.id)
        .where(
            BookMembership.user_id == user,
            BookMembership.active.is_(True),
            Book.deleted.is_(False),
            SyncScope.kind == "book",
        )
    ):
        allowed.add(str(identifier))
        if role != "viewer":
            writable.add(str(identifier))
    return allowed, writable


def history_page(session, principal, *, epoch=None, before=None, limit=100, batch_id=None):
    if type(limit) is not int or not 1 <= limit <= 100:
        raise ApiError("import_history_limit_invalid", 422)
    cursor = _read_history_cursor(before) if before is not None else None

    def read():
        state = _current(session, principal, epoch=epoch)
        stamp = _now(session)
        user = principal.user_id
        allowed, writable = _grants(session, user)
        b, s = ImportBatch, ImportStage
        # Project only counts; a 200k-row batch or mapping must not be loaded
        # into Python to render a single line of history.
        counts = (
            func.jsonb_array_length(b.result["created"]).label("created_count"),
            func.jsonb_array_length(b.result["duplicates"]).label("duplicate_count"),
            b.result["kept_categories"].as_integer().label("kept"),
        )
        target = s.mapping["template_mapping"]["scope_id"].astext
        staged = (
            select(
                s.batch_id.label("id"),
                s.id.label("stage_id"),
                s.created_at,
                s.status,
                s.expires_at,
                s.file_name,
                s.format,
                s.row_count,
                b.source_namespace,
                and_(
                    s.origin_session_id == principal.session_id,
                    s.client_id == principal.client_id,
                    s.origin_purpose == principal.purpose,
                    b.required_scopes.contained_by(sorted(writable)),
                ).label("may_undo"),
                *counts,
            )
            .outerjoin(
                b, and_(s.batch_id == b.id, b.user_id == user, b.sync_epoch == state.sync_epoch)
            )
            .where(
                s.owner_user_id == user,
                s.sync_epoch == state.sync_epoch,
                s.required_scopes.contained_by(sorted(allowed)),
                or_(target.is_(None), target.in_(sorted(allowed))),
                or_(b.id.is_(None), b.required_scopes.contained_by(sorted(allowed))),
            )
        )
        legacy = select(
            b.id,
            b.created_at,
            b.status,
            b.source_namespace,
            b.required_scopes.contained_by(sorted(writable)).label("may_undo"),
            *counts,
        ).where(
            b.user_id == user,
            b.sync_epoch == state.sync_epoch,
            b.required_scopes.contained_by(sorted(allowed)),
            b.result["publication_id"].astext.is_(None),
            ~select(s.id).where(s.batch_id == b.id, s.owner_user_id == user).exists(),
        )

        def page(statement, created, identifier):
            if batch_id is not None:
                statement = statement.where(identifier == batch_id)
            if cursor is not None:
                statement = statement.where(
                    or_(created < cursor[0], and_(created == cursor[0], identifier < cursor[1]))
                )
            return session.execute(
                statement.order_by(created.desc(), identifier.desc()).limit(limit + 1)
            ).all()

        rows = page(staged, s.created_at, s.batch_id) + page(legacy, b.created_at, b.id)
        rows.sort(key=lambda r: (r.created_at, r.id), reverse=True)
        more = len(rows) > limit
        items = []
        for row in rows[:limit]:
            values = row._mapping
            status = row.status
            if status not in TERMINAL_STATES and row.expires_at <= stamp:
                status = "expired"
            new, duplicates = row.created_count or 0, row.duplicate_count or 0
            items.append(
                HistoryEntry(
                    batch_id=str(row.id),
                    stage_id=str(row.stage_id) if "stage_id" in values else None,
                    file_name=values.get("file_name"),
                    format=values.get("format"),
                    source_namespace=row.source_namespace or "file-import",
                    created_at=row.created_at.isoformat(),
                    status=status,
                    row_count=values.get("row_count", new + duplicates),
                    created_count=new,
                    duplicate_count=duplicates,
                    kept_categories=row.kept or 0,
                    can_undo=bool(status == "applied" and row.may_undo and new),
                )
            )
        return HistoryPage(
            batches=items,
            limit=limit,
            has_more=more,
            next_cursor=_history_cursor(rows[limit - 1]) if more else None,
        )

    return run_transaction(session, read, repeatable=True)
