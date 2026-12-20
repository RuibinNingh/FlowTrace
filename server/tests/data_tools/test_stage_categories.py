"""Exercise import planning, durable publication and reversal through the HTTP surface."""

from uuid import UUID, uuid4

import pytest
from sqlalchemy.orm import Session
from sync.helpers import actor, expense, operation, push

from flowtrace_server.imports.models import ImportBatch
from flowtrace_server.imports.staging_schemas import StageMapping
from flowtrace_server.sync.models import SyncEntity

from .test_qianji_export import content, record
from .test_staging_http import PREFIX, headers, post, run, status
from .test_staging_http import stage_http as stage_http
from .test_staging_requirements import parsed, qianji_mapping
from .test_staging_requirements import source_owner as source_owner

pytestmark = pytest.mark.postgres


def prepare(client, engine, owner):
    mapping = qianji_mapping(owner)
    template = mapping["template_mapping"]
    template["category_paths"] = True
    raw = content([record("1", 分类="餐饮", 二级分类="午/餐")])
    stage, _ = parsed(engine, owner, raw, "qianji_xlsx", mapping)
    stage = stage.model_dump()
    root, leaf = "支出 · 餐饮", "支出 · 餐饮 / 午%2F餐"
    path = PREFIX + "/" + stage["stage_id"]
    req = client.get(
        path + "/requirements?stage_version=1&include_stats=true", headers=headers(owner)
    ).json()["items"][0]
    assert req["source_key"] == leaf and req["parent_name"] == "餐饮"
    names = template["category_names"] = {root: str(uuid4()), leaf: str(uuid4())}
    mapping["create_categories"] = [
        dict(
            source_key=key,
            parent_source_key=parent,
            kind="expense",
            client_id=names[key],
            name=name,
        )
        for key, name, parent in ((leaf, "午/餐", root), (root, "餐饮", None))
    ]
    return stage, mapping, path


def change(client, owner, mapping, path):
    return client.put(
        path + "/mapping", headers=headers(owner), json={"stage_version": 1, "mapping": mapping}
    )


@pytest.mark.parametrize("later", ["unused", "edited", "in_use"])
def test_staged_import_creates_and_reverses_a_tree(
    stage_http, postgres_engine, source_owner, later
):
    owner, engine, client = source_owner, postgres_engine, stage_http
    stage, mapping, path = prepare(client, engine, owner)
    ids = list(mapping["template_mapping"]["category_names"].values())
    updated = change(client, owner, mapping, path)
    assert updated.status_code == 200, updated.text
    run(client, engine, updated.json()["parse_job_id"])
    preview = post(client, owner, stage, "preview", {"stage_version": 2})
    assert preview.status_code == 200, preview.text
    run(client, engine, preview.json()["job_id"])
    ready = status(client, owner, stage)
    assert ready["status"] == "ready", ready
    summary = client.get(path + "/summary?stage_version=2", headers=headers(owner)).json()
    assert len(summary["categories_to_create"]) == 2 and summary["row_count"] == 1
    with Session(engine) as session:
        assert all(session.get(SyncEntity, UUID(cid)) is None for cid in ids)
    undo = {"stage_version": 2, "batch_id": stage["batch_id"]}
    body = {**undo, "preview_hash": ready["preview_hash"]}
    queued = post(client, owner, stage, "apply", body)
    run(client, engine, queued.json()["job_id"])
    assert status(client, owner, stage)["status"] == "applied"
    assert post(client, owner, stage, "apply", body).json()["job_id"] == queued.json()["job_id"]
    with Session(engine) as session:
        receipt = session.get(ImportBatch, UUID(stage["batch_id"])).result
        assert len(receipt["created"]) == 1
        bill = session.get(SyncEntity, UUID(receipt["created"][0]))
        assert bill.payload["category_id"] == ids[1]
        child = session.get(SyncEntity, UUID(ids[1]))
        assert child.payload["parent_id"] == ids[0]
        data = dict(child.payload)
    if later == "in_use":
        push(
            engine,
            owner,
            operation(owner.book_id, "bill", expense(owner.book_id, category_id=ids[1])),
        )
    elif later == "edited":
        push(
            engine,
            owner,
            operation(
                owner.book_id,
                "category",
                {**data, "name": "已改名"},
                identifier=ids[1],
                action="update",
                revision="1",
            ),
        )
    reverse = post(client, owner, stage, "undo", undo)
    assert reverse.status_code == 200, reverse.text
    run(client, engine, reverse.json()["job_id"])
    assert status(client, owner, stage)["status"] == "undone"
    other_device = actor(engine, existing_user=owner.principal.user_id)
    entries = client.get("/api/v1/data-tools/import-history", headers=headers(other_device)).json()[
        "batches"
    ]
    assert len(entries) == 1 and entries[0]["created_count"] == 1
    assert entries[0]["kept_categories"] == (0 if later == "unused" else 2)
    assert not entries[0]["can_undo"]
    with Session(engine) as session:
        result = session.get(ImportBatch, UUID(stage["batch_id"])).result
        assert result["kept_categories"] == (0 if later == "unused" else 2)
        assert session.get(SyncEntity, bill.id).deleted
        assert all(session.get(SyncEntity, UUID(cid)).deleted == (later == "unused") for cid in ids)


def test_conflict_reveals_only_authorized_catalog_and_rejects_unrelated_intent(
    stage_http, postgres_engine, source_owner
):
    owner = source_owner
    _, mapping, path = prepare(stage_http, postgres_engine, owner)
    category = operation(
        owner.book_id,
        "category",
        dict(kind="expense", name="餐饮", parent_id=None, icon="", sort_order=0),
    )
    push(postgres_engine, owner, category)
    result = change(stage_http, owner, mapping, path)
    assert result.status_code == 409, result.text
    assert result.json()["error"]["details"] == {"category_id": category["entity_id"]}
    mapping["template_mapping"]["scope_id"] = str(actor(postgres_engine).book_id)
    denied = change(stage_http, owner, mapping, path)
    assert denied.status_code == 403 and denied.json()["error"]["details"] == {}
    mapping["create_categories"][0]["name"] = "未引用"
    assert change(stage_http, owner, mapping, path).status_code == 422


def test_legacy_mapping_stays_byte_compatible():
    template = {"scope_id": str(uuid4()), "timezone": "Asia/Shanghai"}
    normalized = StageMapping(template_mapping=template).model_dump(mode="json")
    assert "create_categories" not in normalized
    assert "category_paths" not in normalized["template_mapping"]
