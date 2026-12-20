"""Staged category intent, never extra file rows or public bulk operations."""

from uuid import UUID, uuid5

from sqlalchemy import select

from flowtrace_server.auth.errors import ApiError, CategoryConflict
from flowtrace_server.books.permissions import authorize_scope
from flowtrace_server.sync.commands import apply_command
from flowtrace_server.sync.common import CommandRejected, current_entity
from flowtrace_server.sync.models import SyncEntity
from flowtrace_server.sync.schemas import Operation

from .parsers import digest
from .qianji_export import category_segment
from .staging_models import ImportStageRequirement
from .staging_schemas import StageMapping


def _invalid():
    raise ApiError("import_category_plan_invalid", 422)


def category_commands(mapping, batch_id):
    """Stable parent-first order, also reconstructible after source cleanup."""
    template = mapping.template_mapping
    if not mapping.create_categories:
        return ()
    if not template or mapping.scope_mapping or mapping.resource_mapping:
        _invalid()
    names = template.category_names
    commands, seen, ids = [], set(), set()
    for item in sorted(mapping.create_categories, key=lambda i: i.parent_source_key is not None):
        parent_id = names.get(item.parent_source_key)
        if (
            names.get(item.source_key) != item.client_id
            or item.source_key in seen
            or item.client_id in ids
            or item.name != item.name.strip()
            or "\x00" in item.name
            or (item.parent_source_key and (not parent_id or parent_id == item.client_id))
        ):
            _invalid()
        seen.add(item.source_key)
        ids.add(item.client_id)
        commands.append(
            Operation.model_validate(
                {
                    "operation_id": str(uuid5(batch_id, "create-category:" + item.client_id)),
                    "entity_id": item.client_id,
                    "scope_id": template.scope_id,
                    "entity_type": "category",
                    "action": "create",
                    "base_revision": "0",
                    "depends_on": None,
                    "payload": {
                        "name": item.name,
                        "kind": item.kind,
                        "parent_id": parent_id,
                        "icon": "",
                        "sort_order": 0,
                        "archived": False,
                    },
                }
            )
        )
    return tuple(commands)


def _sources(stage, mapping, references):
    template = mapping.template_mapping
    old_template = StageMapping.model_validate(stage.mapping).template_mapping
    if (
        not stage.format.startswith("qianji_")
        or not template
        or not old_template
        or old_template.category_paths != template.category_paths
        or stage.requirements_version != stage.stage_version
    ):
        _invalid()
    eligible = {}
    for key, stats in references:
        prefix, sep, label = key.partition(" · ")
        kind = {"收入": "income", "支出": "expense"}.get(prefix) if sep else None
        if not kind:
            label = key
        parent = (stats or {}).get("parent_name")
        parent_key = None
        if parent:
            parent_key = prefix + " · " + category_segment(parent)
            if not kind or not template.category_paths or not key.startswith(parent_key + " / "):
                _invalid()
            eligible[parent_key] = (parent.strip(), kind, None)
            label = key[len(parent_key) + 3 :]
        if kind and template.category_paths:
            label = label.replace("%2F", "/").replace("%25", "%")
        eligible[key] = (label.strip(), kind, parent_key)
    for item in mapping.create_categories:
        expected = eligible.get(item.source_key)
        if not expected or expected != (
            item.name,
            expected[1] or item.kind,
            item.parent_source_key,
        ):
            _invalid()


def validate_stage_categories(session, principal, stage, mapping):
    commands = category_commands(mapping, stage.batch_id)
    if not commands:
        return
    references = session.execute(
        select(ImportStageRequirement.source_key, ImportStageRequirement.stats).where(
            ImportStageRequirement.stage_id == stage.id,
            ImportStageRequirement.parsed_version == stage.stage_version,
            ImportStageRequirement.kind == "category",
            ImportStageRequirement.source_kind == "name",
        )
    )
    _sources(stage, mapping, references)
    check_catalog(session, principal, commands)


def check_catalog(session, principal, commands):
    scope_id = UUID(commands[0].scope_id)
    if authorize_scope(session, principal, scope_id, write=True).scope.kind != "book":
        raise ApiError("scope_forbidden", 403)
    names, parents = {}, {}
    for category in session.scalars(
        select(SyncEntity).where(
            SyncEntity.scope_id == scope_id,
            SyncEntity.deleted.is_(False),
            SyncEntity.entity_type == "category",
        )
    ):
        data = category.payload
        names[data["kind"], data["parent_id"], data["name"].strip().casefold()] = category.id
        if not data["parent_id"] and not data.get("archived", False):
            parents[str(category.id)] = data["kind"]
    for command in commands:
        data = command.payload
        if (
            command.scope_id != str(scope_id)
            or command.entity_type != "category"
            or command.action != "create"
            or (data.parent_id and parents.get(data.parent_id) != data.kind)
        ):
            _invalid()
        key = data.kind, data.parent_id, data.name.casefold()
        if key in names:
            if names[key] is None:
                _invalid()
            raise CategoryConflict(names[key])
        if current_entity(session, UUID(command.entity_id)) is not None:
            raise ApiError("id_conflict", 409)
        names[key] = None
        if not data.parent_id:
            parents[command.entity_id] = data.kind


def proof(command):
    return {
        "id": command.entity_id,
        "scope_id": command.scope_id,
        "revision": 1,
        "payload_hash": digest(command.payload.model_dump()),
    }


def install_categories(session, principal, body, scopes, changed, budget):
    commands = getattr(body, "category_commands", ())
    if not commands:
        return []
    budget()
    if UUID(commands[0].scope_id) not in scopes:
        _invalid()
    check_catalog(session, principal, commands)
    receipts = []
    for command in commands:
        budget()
        try:
            _, events = apply_command(session, principal, command, None, scopes)
        except CommandRejected as error:
            raise ApiError(error.code, error.status) from None
        for event in events:
            changed[(event.scope_id, event.entity_type, event.entity_id)] = event
        receipts.append(proof(command))
    return receipts


def undo_categories(session, principal, batch, scopes, changed, budget):
    kept = 0
    for receipt in reversed(batch.result.get("category_receipts", [])):
        budget()
        entity = current_entity(session, UUID(receipt["id"]))
        if entity is None or entity.deleted:
            continue
        if (
            entity.entity_type != "category"
            or str(entity.scope_id) != receipt["scope_id"]
            or entity.scope_id not in scopes
            or entity.revision != receipt["revision"]
            or digest(entity.payload) != receipt["payload_hash"]
        ):
            kept += 1
            continue
        command = Operation.model_validate(
            {
                "operation_id": str(uuid5(batch.id, "undo-category:" + receipt["id"])),
                "entity_id": receipt["id"],
                "scope_id": receipt["scope_id"],
                "entity_type": "category",
                "action": "delete",
                "base_revision": str(entity.revision),
                "depends_on": None,
                "payload": {},
            }
        )
        try:
            _, events = apply_command(session, principal, command, entity, scopes)
        except CommandRejected as error:
            if error.code == "entity_in_use":
                kept += 1
                continue
            raise ApiError(error.code, error.status) from None
        for event in events:
            changed[(event.scope_id, event.entity_type, event.entity_id)] = event
    return kept
