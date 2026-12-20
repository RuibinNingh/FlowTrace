from types import SimpleNamespace
from uuid import uuid4

import pytest
from sync.helpers import actor, expense

from flowtrace_server.imports.parsers import digest
from flowtrace_server.imports.staging_summary import summarize

from .test_staging_http import PREFIX, create, headers, post, run, status, upload_seal
from .test_staging_http import stage_http as stage_http
from .test_staging_parsers import source_file
from .test_staging_requirements import parsed, qianji_file, qianji_mapping
from .test_staging_requirements import source_owner as source_owner


def test_multi_currency_duplicate_and_refund_summary():
    stage = SimpleNamespace(
        id=uuid4(), stage_version=7, preview_hash="f" * 64, row_count=6, mapping={}
    )
    value = summarize(
        stage,
        [
            ("new", "bill", "expense", "CNY", 2, 2, 2**63 + 5, "2026-10-02", "2026-10-04", 0),
            ("duplicate", "bill", "expense", "CNY", 2, 1, 200, "2025-10-01", "2025-10-01", 0),
            ("new", "bill", "income", "JPY", 0, 1, 510, "2026-10-05", "2026-10-05", 0),
            ("new", "bill", "refund", "CNY", 2, 1, 100, "2026-10-06", "2026-10-06", 1),
            ("new", "category", None, None, None, 1, None, None, None, 0),
        ],
    )
    assert value.by_status == {"new": 5, "duplicate": 1, "invalid": 0}
    assert value.linked_refunds == 1 and value.by_bill_type["expense"] == 2
    assert value.totals[0].expense_minor == str(2**63 + 5)
    assert value.totals[0].refund_minor == "100" and value.totals[1].income_minor == "510"
    assert value.date_range.first == "2026-10-02" and value.date_range.last == "2026-10-06"


@pytest.mark.postgres
def test_private_preview_summary_is_bound_to_hash_and_version(
    stage_http, postgres_engine, source_owner
):
    owner = source_owner
    rows = [
        {
            "entity_type": "bill",
            "source_id": str(uuid4()),
            "scope_id": str(owner.book_id),
            "payload": expense(owner.book_id, amount=str(amount)),
        }
        for amount in (9007199254740993, 512)
    ]
    content = source_file("flowtrace_json", rows)
    stage, body, _ = create(stage_http, postgres_engine, owner, content)
    path = PREFIX + f"/{stage['stage_id']}/summary"

    def get(who=owner, version=1):
        return stage_http.get(path, headers=headers(who), params={"stage_version": version})

    assert get().status_code == 409
    run(stage_http, postgres_engine, upload_seal(stage_http, owner, stage, body, content)["job_id"])
    assert get().status_code == 409
    job = post(stage_http, owner, stage, "preview", {"stage_version": 1})
    run(stage_http, postgres_engine, job.json()["job_id"])
    current = status(stage_http, owner, stage)
    assert current["status"] == "ready", current["status"]
    assert get(version=2).status_code == 409
    assert get(actor(postgres_engine)).status_code == 404
    assert get(actor(postgres_engine, existing_user=owner.principal.user_id)).status_code == 409
    response = get()
    assert response.status_code == 200 and "no-store" in response.headers["cache-control"]
    value = response.json()
    assert value["preview_hash"] == current["preview_hash"]
    assert value["by_status"] == {"new": 2, "duplicate": 0, "invalid": 0}
    assert value["totals"][0]["expense_minor"] == str(9007199254740993 + 512)


@pytest.mark.postgres
def test_requirement_stats_preserve_hash_and_legacy_shape(
    stage_http, postgres_engine, source_owner
):
    records = [
        dict(时间="2026-10-21", 类型="支出", 金额=v, 分类="午饭", 标签="午餐#午餐")
        for v in ("42.25", "12.10")
    ]
    stage, _ = parsed(
        postgres_engine,
        source_owner,
        qianji_file(records),
        "qianji_csv",
        qianji_mapping(source_owner),
    )
    path = PREFIX + f"/{stage.stage_id}/requirements?stage_version=1"
    raw = stage_http.get(path, headers=headers(source_owner)).json()
    detail = stage_http.get(path + "&include_stats=true", headers=headers(source_owner)).json()
    assert digest(raw["items"]) == raw["requirements_hash"] == detail["requirements_hash"]
    assert len(raw["items"]) == 2
    for basic, item in zip(raw["items"], detail["items"], strict=True):
        assert item.pop("row_count") == 2
        assert item.pop("totals") == [
            {"currency": "CNY", "currency_scale": 2, "amount_minor": "5435"}
        ]
        assert item == basic
