"""Bounded structured diagnostics; callers cannot emit request bodies or exceptions."""

import json
import logging
import math
import re
import threading
from contextvars import ContextVar
from datetime import UTC, datetime
from pathlib import Path
from uuid import UUID, uuid4

from .failure import describe, project
from .import_codes import IMPORT_FIELDS, IMPORT_FORMATS
from .policy import DiagnosticPolicy, collect
from .store import DiagnosticStore as DiagnosticStore

request_id_context: ContextVar[str | None] = ContextVar("request_id", default=None)
request_details_context: ContextVar[dict | None] = ContextVar("request_details", default=None)
LOGGER = logging.getLogger("flowtrace")
_configuration_lock = threading.Lock()
SAFE_ROUTES = {"unmatched"}
EVENTS = {
    "safe",
    "http_request",
    "request_failed",
    "readiness_failed",
    "sync_commit",
    "sync_replay",
    "sync_conflict",
    "sync_rejected",
    "job_failed",
    "attachment_staged",
    "attachment_completed",
    "attachment_gc",
    "diagnostic_export",
    "import_parse_checked",
    "mcp_tool",
}
# Error codes are constants in this codebase. Checking the shape instead of a
# copied list means a newly added code can never silently disappear.
_NAME = re.compile(r"[a-z0-9_.]{1,64}\Z")

# These, and a signed-in user's rejected request, are kept apart from routine
# traffic so that ordinary requests cannot push them out.
PROBLEM_EVENTS = {"request_failed", "readiness_failed", "job_failed", "sync_rejected"}


def is_problem(fields: dict) -> bool:
    if fields.get("event") in PROBLEM_EVENTS:
        return True
    status = fields.get("status_code")
    return (
        fields.get("event") == "http_request"
        and type(status) is int
        and (status >= 500 or (status >= 400 and fields.get("user_id") is not None))
    )


def annotate(**fields: object) -> None:
    """Add to the current request's records. A copied thread context shares it."""
    details = request_details_context.get()
    if details is not None:
        details.update(fields)


def register_routes(routes) -> None:
    """Only application-defined route templates, never request URLs."""

    # Locked FastAPI versions may include routers lazily. Their original paths
    # plus the declared include prefix remain code-defined templates.
    def walk(values, prefix="", ancestors=frozenset()):
        for route in values:
            path = getattr(route, "path", None)
            if isinstance(path, str):
                SAFE_ROUTES.add(prefix + path)
            nested = getattr(route, "original_router", None)
            if nested is not None and id(nested) not in ancestors:
                context = getattr(route, "include_context", None)
                extra = getattr(context, "prefix", "")
                if isinstance(extra, str):
                    walk(nested.routes, prefix + extra, ancestors | {id(nested)})

    walk(routes)


def safe_payload(fields: dict, timestamp: datetime | None = None) -> dict:
    payload = {
        "timestamp": (timestamp or datetime.now(UTC)).astimezone(UTC).isoformat(),
        "service": "flowtrace-api",
    }
    if not isinstance(fields.get("event"), str) or fields["event"] not in EVENTS:
        return {**payload, "event": "record_omitted"}
    payload["event"] = fields["event"]
    for key in (
        "event_id",
        "request_id",
        "operation_id",
        "user_id",
        "scope_id",
        "entity_id",
        "stage_id",
    ):
        try:
            payload[key] = str(UUID(str(fields.get(key))))
        except (ValueError, TypeError, AttributeError):
            pass
    if isinstance(fields.get("method"), str) and fields["method"] in {
        "GET",
        "HEAD",
        "OPTIONS",
        "POST",
        "PUT",
        "PATCH",
        "DELETE",
    }:
        payload["method"] = fields["method"]
    route = fields.get("route")
    if isinstance(route, str) and len(route) <= 160 and route in SAFE_ROUTES:
        payload["route"] = route
    for key in ("code", "job"):
        if isinstance(fields.get(key), str) and _NAME.match(fields[key]):
            payload[key] = fields[key]
    payload.update(project(fields))
    for key, upper in (
        ("status_code", 599),
        ("size_bytes", 10 * 1024 * 1024),
        ("count", 1_000_000),
        ("error_count", 1_000_000),
        ("row", 200_001),
    ):
        value = fields.get(key)
        if type(value) is int and 0 <= value <= upper:
            payload[key] = value
    if fields.get("event") == "mcp_tool":
        # Only a name from the code, never what the client sent.
        from flowtrace_server.ai_access.tools import TOOLS

        if isinstance(fields.get("tool"), str) and fields["tool"] in TOOLS:
            payload["tool"] = fields["tool"]
    if fields.get("event") == "import_parse_checked":
        if isinstance(fields.get("format"), str) and fields["format"] in IMPORT_FORMATS:
            payload["format"] = fields["format"]
        if isinstance(fields.get("field"), str) and fields["field"] in IMPORT_FIELDS:
            payload["field"] = fields["field"]
    value = fields.get("duration_ms")
    if type(value) in {int, float} and math.isfinite(value) and 0 <= value <= 3_600_000:
        payload["duration_ms"] = round(value, 3)
    return payload


class JsonFormatter(logging.Formatter):
    def format(self, record: logging.LogRecord) -> str:
        payload = safe_payload(getattr(record, "safe_fields", {}))
        payload["level"] = (
            record.levelname
            if record.levelname in {"INFO", "WARNING", "ERROR", "DEBUG"}
            else "INFO"
        )
        return json.dumps(payload, separators=(",", ":"), ensure_ascii=True)


class StoreHandler(logging.Handler):
    def __init__(self):
        super().__init__()
        # This router owns no mutable target state. Per-policy/store locks
        # serialize their own files; a global handler lock would let one app's
        # slow policy probe block unrelated applications' collection.
        self.lock = None

    def handle(self, record: logging.LogRecord):
        # Python 3.13's base Handler.handle uses ``with self.lock``. This
        # router intentionally has no process-wide I/O lock: policies and
        # stores own their locks, so one slow application cannot block another.
        accepted = self.filter(record)
        if isinstance(accepted, logging.LogRecord):
            record = accepted
        if accepted:
            self.emit(record)
        return accepted

    def emit(self, record: logging.LogRecord) -> None:
        collect(safe_payload(getattr(record, "safe_fields", {})), level=record.levelno)


def configure_logging(level: str, directory: Path | None = None, *, runtime_reader=None):
    """Configure process stderr and one context router; never bind a global app.

    An optional directory returns an unbound policy. Legacy test/CLI callers
    must explicitly provide a trusted reader and bind that returned policy.
    """
    with _configuration_lock:
        handler = next((h for h in LOGGER.handlers if getattr(h, "_flowtrace", False)), None)
        if handler is None:
            handler = logging.StreamHandler()
            handler.setFormatter(JsonFormatter())
            handler._flowtrace = True
            LOGGER.addHandler(handler)
        handler.setLevel(level)
        if not any(isinstance(h, StoreHandler) for h in LOGGER.handlers):
            LOGGER.addHandler(StoreHandler())
        # Each policy applies its own threshold; another application's level
        # cannot prevent this application's events from reaching its router.
        LOGGER.setLevel(logging.DEBUG)
        LOGGER.propagate = False
    return (
        DiagnosticPolicy(
            directory, os_enabled=True, runtime_reader=runtime_reader, minimum_level=level
        )
        if directory is not None
        else None
    )


def event(name: str, *, error: BaseException | None = None, **fields: object) -> None:
    details = request_details_context.get() or {}
    safe = {
        "event": name,
        "event_id": str(uuid4()),
        "request_id": request_id_context.get(),
        "user_id": details.get("user_id"),
        **fields,
    }
    try:
        if error is not None:
            safe.update(describe(error))
        level = logging.ERROR if is_problem(safe) else logging.INFO
        LOGGER.log(level, "", extra={"safe_fields": safe})
    except Exception:
        # Diagnostics are not a business receipt. Logging failure must not retry a committed write.
        pass
