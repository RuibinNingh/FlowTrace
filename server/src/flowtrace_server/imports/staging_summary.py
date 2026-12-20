"""Authoritative, source-private totals for a single immutable preview cut."""

from collections import Counter, defaultdict

from sqlalchemy import Numeric, cast, func, select

from flowtrace_server.auth.errors import ApiError
from flowtrace_server.sync.common import run_transaction

from .staging import _current, _stage
from .staging_models import ImportStageRow
from .staging_schemas import StageSummary


def _aggregate(session, stage):
    row = ImportStageRow
    entity = row.row_payload["entity_type"].astext
    payload = row.row_payload["payload"]
    kind = payload["bill_type"].astext
    money = payload["money"]
    code, scale = money["currency"].astext, money["currency_scale"].astext
    day = payload["business_date"].astext
    # PostgreSQL numeric sums do not overflow bigint or round via binary64.
    group = (row.preview_status, entity, kind, code, scale)
    query = (
        select(
            *group,
            func.count(),
            func.sum(cast(money["amount_minor"].astext, Numeric(38, 0))),
            func.min(day),
            func.max(day),
            func.count().filter(payload["allocations"][0].is_not(None)),
        )
        .where(
            row.stage_id == stage.id,
            row.parsed_version == stage.stage_version,
            row.preview_version == stage.preview_version,
        )
        .group_by(*group)
    )
    return session.execute(query)


def summarize(stage, groups):
    counts = Counter(new=0, duplicate=0, invalid=0)
    by_type = Counter(expense=0, income=0, refund=0, reimbursement=0, transfer=0)
    totals, dates, linked = defaultdict(Counter), [], 0
    for status, entity, kind, currency, scale, count, amount, first, last, links in groups:
        if status not in {"new", "duplicate"}:
            raise ApiError("import_stage_preview_changed", 409)
        counts[status] += count
        if status != "new" or entity != "bill":
            continue
        if not (kind and currency and scale is not None and first and last and amount):
            raise ApiError("import_stage_preview_changed", 409)
        by_type[kind] += count
        dates.extend((first, last))
        totals[currency, int(scale)][kind] += int(amount)
        if kind == "refund":
            linked += links
    if sum(counts.values()) != stage.row_count:
        raise ApiError("import_stage_preview_changed", 409)
    return StageSummary(
        stage_id=str(stage.id),
        stage_version=stage.stage_version,
        preview_hash=stage.preview_hash,
        row_count=stage.row_count,
        by_status=dict(counts),
        by_bill_type=dict(by_type),
        totals=[
            {
                "currency": code,
                "currency_scale": scale,
                **{
                    kind + "_minor": str(values[kind])
                    for kind in ("expense", "income", "refund", "reimbursement")
                },
            }
            for (code, scale), values in sorted(totals.items())
        ],
        date_range={"first": min(dates), "last": max(dates)} if dates else None,
        linked_refunds=linked,
        categories_to_create=[c["source_key"] for c in stage.mapping.get("create_categories", [])],
    )


def stage_summary(session, principal, stage_id, *, stage_version):
    def read():
        state = _current(session, principal)
        stage = _stage(session, principal, stage_id, state, version=stage_version)
        if stage.source_released_at is not None:
            raise ApiError("import_stage_source_released", 410)
        if (
            stage.status not in {"ready", "applying", "applied", "undoing", "undone"}
            or not stage.preview_hash
            or not stage.preview_version
        ):
            raise ApiError("import_stage_summary_unavailable", 409)
        return summarize(stage, _aggregate(session, stage))

    return run_transaction(session, read)
