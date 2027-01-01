"""After something breaks, the cause must still be there to read."""

import json
from datetime import UTC, datetime, timedelta
from uuid import uuid4

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy import text

from flowtrace_server.api.middleware import RequestContextMiddleware
from flowtrace_server.auth.errors import ApiError, api_error_handler
from flowtrace_server.diagnostics import (
    annotate,
    configure_logging,
    event,
    register_routes,
    safe_payload,
)
from flowtrace_server.diagnostics.failure import describe
from flowtrace_server.diagnostics.policy import DiagnosticPolicy, bind_diagnostics
from flowtrace_server.diagnostics.store import (
    DiagnosticStore,
    Limits,
    export_all,
    find_requests,
    recent_problems,
)
from flowtrace_server.domain.money import DomainError, parse_display

SECRET = "PRIVATE_NOTE_87654321"


@pytest.fixture(autouse=True)
def logging_ready():
    configure_logging("INFO")


@pytest.fixture
def service(tmp_path):
    policy = DiagnosticPolicy(tmp_path / "d", os_enabled=True, runtime_reader=lambda: True)
    app = FastAPI()
    app.state.diagnostic_policy = policy
    app.add_exception_handler(ApiError, api_error_handler)
    app.add_middleware(RequestContextMiddleware)

    @app.get("/crash")
    def crash():
        try:
            safe_payload(None)  # A real position inside the package.
        except AttributeError:
            raise KeyError(SECRET)  # noqa: B904

    @app.get("/rejected")
    def rejected():
        annotate(user_id=str(uuid4()))
        raise ApiError("bill_not_yours", 409)

    @app.get("/anonymous")
    def anonymous():
        raise ApiError("authentication_required", 401)

    @app.get("/api/v1/sync/notify")
    def notify():
        return {}

    register_routes(app.routes)
    return TestClient(app), policy.directory


def test_a_crash_leaves_its_type_and_position_but_never_its_text(service, capsys):
    client, root = service
    response = client.get("/crash")
    assert response.status_code == 500 and SECRET not in response.text
    crash = next(r for r in recent_problems(root) if r["event"] == "request_failed")
    assert crash["error_type"] == "KeyError" and crash["cause_type"] == "AttributeError"
    assert crash["frames"][0].startswith("diagnostics/__init__.py:")
    assert crash["frames"][0].endswith(" safe_payload")
    assert crash["route"] == "/crash" and crash["method"] == "GET"
    assert crash["request_id"] == response.headers["x-request-id"]
    exported = export_all(root).decode()
    assert "KeyError" in exported and SECRET not in exported
    assert SECRET not in capsys.readouterr().err


def test_a_rejection_says_which_rule_and_a_stranger_is_routine(service):
    client, root = service
    client.get("/rejected")
    client.get("/anonymous")
    assert [r["code"] for r in recent_problems(root)] == ["bill_not_yours"]
    exported = export_all(root).decode()
    assert "authentication_required" in exported
    assert "user_id" not in exported


def test_a_quiet_poll_is_not_recorded(service):
    client, root = service
    assert client.get("/api/v1/sync/notify").status_code == 200
    assert b"sync/notify" not in export_all(root)


def test_database_errors_keep_only_postgres_identifiers():
    class Diagnosis:
        constraint_name = "bills_pkey"

    class Native(Exception):
        sqlstate, diag = "23505", Diagnosis()

    class Wrapped(Exception):
        orig = Native(SECRET)

    try:
        raise Wrapped(SECRET)
    except Wrapped as error:
        record = safe_payload({"event": "job_failed", **describe(error)})
    assert record["sqlstate"] == "23505" and record["constraint"] == "bills_pkey"
    assert SECRET not in json.dumps(record)


def test_a_cause_the_code_hides_stays_hidden():
    try:
        try:
            parse_display(SECRET, "CNY", 2)
        except (DomainError, ValueError):
            raise RuntimeError from None
    except RuntimeError as error:
        assert "cause_type" not in describe(error)


def test_stored_positions_are_checked_again_when_read():
    record = safe_payload(
        {
            "event": "request_failed",
            "error_type": "bad type " + SECRET,
            "constraint": SECRET,
            "frames": [SECRET, "sync/writer.py:12 apply", "C:/Users/me/x.py:1 y"],
        }
    )
    assert record["frames"] == ["sync/writer.py:12 apply"]
    assert SECRET not in json.dumps(record)


def fill(store, day, count):
    path = store.root / f"flowtrace-{day.date().isoformat()}.jsonl"
    store.append({"event": "safe"}, day)
    with path.open("ab") as stream:
        for index in range(count):
            stamp = (day + timedelta(seconds=index)).isoformat()
            stream.write(
                json.dumps(
                    {"timestamp": stamp, "event": "http_request", "request_id": str(uuid4())}
                ).encode()
                + b"\n"
            )


def test_an_oversized_export_drops_the_oldest_and_keeps_the_newest(tmp_path):
    root = tmp_path / "d"
    store = DiagnosticStore(root)
    now = datetime.now(UTC)
    for days in (3, 2, 1, 0):
        fill(store, now - timedelta(days=days), 3000)
    marker = str(uuid4())
    assert store.append({"event": "safe", "operation_id": marker}, now + timedelta(hours=1))
    policy = DiagnosticPolicy(root, os_enabled=True, runtime_reader=lambda: True)
    with bind_diagnostics(policy):
        event("job_failed", code="job_execution_unavailable", error=ValueError(SECRET))
    for content in (store.export(), export_all(root)):
        assert len(content) <= 1024 * 1024
        lines = [json.loads(line) for line in content.splitlines()]
        assert lines[-1]["export_truncated"] is True
        assert any(line.get("operation_id") == marker for line in lines)
        stamps = [line["timestamp"] for line in lines if "timestamp" in line]
        assert stamps == sorted(stamps)
        assert stamps[0] > (now - timedelta(days=3)).isoformat()
    assert b"job_failed" in export_all(root)


def test_rotated_files_of_one_day_are_ordered_and_cleaned_oldest_first(tmp_path):
    limits = Limits(file_bytes=512, total_bytes=1024, record_bytes=256, export_bytes=4096)
    store = DiagnosticStore(tmp_path / "d", limits)
    ids = [str(uuid4()) for _ in range(12)]
    start = datetime(2026, 12, 31, tzinfo=UTC)
    for index, value in enumerate(ids):
        store.append({"event": "safe", "operation_id": value}, start + timedelta(seconds=index))
    kept = [json.loads(line).get("operation_id") for line in store.export().splitlines()[1:]]
    assert kept and kept == ids[-len(kept) :]


def test_routine_traffic_never_pushes_a_problem_out(tmp_path):
    root = tmp_path / "d"
    limits = Limits(file_bytes=2048, total_bytes=4096)
    policy = DiagnosticPolicy(
        root,
        os_enabled=True,
        runtime_reader=lambda: True,
        store_factory=lambda path: DiagnosticStore(path, limits),
    )
    request = str(uuid4())
    with bind_diagnostics(policy):
        event("request_failed", code="internal_error", request_id=request, error=KeyError())
        for _ in range(60):
            event("safe", operation_id=str(uuid4()))
    assert find_requests(root, frozenset({request}))[0]["error_type"] == "KeyError"


def test_a_busy_settings_probe_does_not_lose_a_problem(tmp_path):
    answers = iter([False, False, True, True])
    policy = DiagnosticPolicy(
        tmp_path / "d", os_enabled=True, runtime_reader=lambda: next(answers, True)
    )
    with bind_diagnostics(policy):
        event("request_failed", code="internal_error")
    assert len(recent_problems(policy.directory)) == 1


def test_an_answer_someone_waits_for_is_asked_again_while_the_probe_is_busy(tmp_path):
    answers = iter([False, False, True])
    policy = DiagnosticPolicy(tmp_path / "d", os_enabled=True, runtime_reader=lambda: next(answers))
    assert policy.settled()
    asked = []
    off = DiagnosticPolicy(tmp_path / "e", os_enabled=True, runtime_reader=lambda: asked.append(1))
    assert not off.settled() and len(asked) == 4
    off.close()
    assert not off.settled() and len(asked) == 4


# ---------------------------------------------------------------- real service


def test_real_users_read_only_their_own_failures(postgres_engine, tmp_path, monkeypatch):
    from flowtrace_server.auth.dependencies import Principal, get_principal
    from flowtrace_server.config import Settings
    from flowtrace_server.main import create_app

    app = create_app(Settings(_env_file=None, environment="test", data_directory=tmp_path / "data"))
    app.state.engine = postgres_engine
    busy = []
    policy = DiagnosticPolicy(
        tmp_path / "p", os_enabled=True, runtime_reader=lambda: not (busy and busy.pop())
    )
    app.state.diagnostic_policy = policy
    people = {"a": uuid4(), "b": uuid4()}

    from fastapi import Request

    def principal(request: Request):
        user = people[request.headers["x-person"]]
        annotate(user_id=str(user))
        return Principal(user, uuid4(), uuid4(), "api_native", frozenset())

    app.dependency_overrides[get_principal] = principal

    @app.get("/broken")
    def broken(request: Request):
        principal(request)
        with postgres_engine.connect() as connection:
            connection.execute(text("INSERT INTO server_state DEFAULT VALUES"))

    client = TestClient(app)
    failed = client.get("/broken", headers={"x-person": "a"}).headers["x-request-id"]

    def ask(person, value=failed):
        reply = client.post(
            "/api/v1/diagnostics/lookup",
            json={"request_ids": [value]},
            headers={"x-person": person},
        )
        assert reply.status_code == 200
        return reply.json()

    busy[:] = [True, True]
    found = ask("a")["records"]
    crash = next(r for r in found if r["event"] == "request_failed")
    assert crash["error_type"] == "IntegrityError" and crash["sqlstate"].startswith("23")
    assert "user_id" not in crash
    assert ask("b") == ask("a", str(uuid4())) == {"available": True, "records": []}
    too_many = client.post(
        "/api/v1/diagnostics/lookup",
        json={"request_ids": [str(uuid4()) for _ in range(21)]},
        headers={"x-person": "a"},
    )
    assert too_many.status_code == 422
