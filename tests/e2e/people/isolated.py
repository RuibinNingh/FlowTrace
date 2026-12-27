"""One throwaway server for shared books: its own PostgreSQL, API and worker.

Everything lives below the ignored ``work/people-live``. Only loopback ports
55471 and 18086 are used; no other cluster, database or service is touched.

    python tests/e2e/people/isolated.py            run the Flutter live test
    python tests/e2e/people/isolated.py --serve    keep it up for a browser
    python tests/e2e/people/isolated.py --pytest server/tests/people ...
"""

from __future__ import annotations

import argparse
import json
import logging
import os
import secrets
import subprocess
import sys
from contextlib import contextmanager
from pathlib import Path
from threading import Event, Thread
from time import monotonic, sleep
from uuid import uuid4

ROOT = Path(__file__).resolve().parents[3]
WORK = ROOT / "work/people-live"
BINARY = ROOT / "work/flowtrace-dev/postgresql/pgsql/bin"
FLUTTER = Path("C:/Ruibin_Ningh/app/FlutterSDK/flutter/bin/flutter.bat")
HOST, PG_PORT, PORT = "127.0.0.1", 55471, 18086
HIDDEN = getattr(subprocess, "CREATE_NO_WINDOW", 0)
sys.path.insert(0, str(ROOT / "server/src"))


def _run(name, *args, check=True):
    with (WORK / "cluster.log").open("ab") as log:
        return subprocess.run(
            [str(BINARY / name), *map(str, args)],
            stdout=log,
            stderr=log,
            check=check,
            creationflags=HIDDEN,
        ).returncode


def cluster() -> str:
    """Start the throwaway cluster and return its administrator password."""
    data, secret = WORK / "pg", WORK / "postgres-secret"
    if not (data / "PG_VERSION").exists():
        WORK.mkdir(parents=True, exist_ok=True)
        secret.write_text(secrets.token_urlsafe(24), encoding="ascii")
        _run(
            "initdb.exe", "-D", data, "-U", "people", f"--pwfile={secret}",
            "--auth=scram-sha-256", "--encoding=UTF8", "--locale=C",
        )  # fmt: skip
    if _run("pg_ctl.exe", "-D", data, "status", check=False):
        # Nothing here outlives a run, so durability is traded for speed.
        options = f"-p {PG_PORT} -c listen_addresses={HOST} -c fsync=off -c max_connections=60"
        _run("pg_ctl.exe", "-D", data, "-l", WORK / "postgres.log", "-w", "-o", options, "start")
    return secret.read_text(encoding="ascii")


def stop_cluster() -> None:
    _run("pg_ctl.exe", "-D", WORK / "pg", "-m", "fast", "-w", "stop", check=False)


def database() -> str:
    """Create an empty database and return its URL."""
    import psycopg

    password, name = cluster(), "flowtrace_test_people_" + uuid4().hex[:9]
    admin = f"postgresql://people:{password}@{HOST}:{PG_PORT}/postgres"
    with psycopg.connect(admin, autocommit=True) as connection:
        connection.execute(f"CREATE DATABASE {name}")
    return f"postgresql+psycopg://people:{password}@{HOST}:{PG_PORT}/{name}"


@contextmanager
def service(origins=()):
    """Run the API and the worker from this checkout against a new database."""
    run = WORK / "runs" / uuid4().hex[:12]
    run.mkdir(parents=True)
    os.environ.update(
        FLOWTRACE_ENVIRONMENT="test",
        FLOWTRACE_DATABASE_URL=database(),
        FLOWTRACE_DATA_DIRECTORY=str(run / "data"),
    )
    import uvicorn
    from alembic import command
    from flowtrace_server.auth.service import create_user
    from flowtrace_server.config import Settings
    from flowtrace_server.main import create_app
    from flowtrace_server.persistence.database import build_engine, migration_config
    from flowtrace_server.worker.runtime import Worker
    from sqlalchemy.orm import Session

    command.upgrade(migration_config(), "head")
    settings = Settings(_env_file=None, diagnostics_enabled=False, cors_origins=list(origins))
    engine, accounts = build_engine(settings), {}
    with Session(engine) as session:
        for name in ("xiaoman", "aning", "ajie"):
            password = secrets.token_urlsafe(18)
            user = create_user(session, name, password)
            accounts[name] = {"password": password, "id": str(user.id)}
        session.commit()
    config = {"server": f"http://{HOST}:{PORT}", "accounts": accounts, "run": str(run)}
    (run / "config.json").write_text(json.dumps(config), encoding="utf-8")
    server = uvicorn.Server(
        uvicorn.Config(
            create_app(settings), host=HOST, port=PORT, access_log=False, log_level="warning"
        )
    )
    stopped = Event()

    def elapse():
        """A file named ``elapse`` in the run folder ends every waiting closure."""
        if not (run / "elapse").exists():
            return
        with engine.begin() as connection:
            connection.exec_driver_sql(
                "UPDATE users SET closing_at = closing_at - interval '744 hours', "
                "close_due_at = close_due_at - interval '744 hours' "
                "WHERE close_request_id IS NOT NULL"
            )
            connection.exec_driver_sql(
                "UPDATE background_jobs SET available_at = now() "
                "WHERE kind = 'account_close' AND status = 'pending'"
            )
        (run / "elapse").unlink()

    def work():
        worker = Worker(engine, settings)
        try:
            while not stopped.wait(0.25):
                try:
                    elapse()
                    worker.run_once()
                except Exception:
                    logging.getLogger("people-live").exception("worker")
        finally:
            worker.close()

    threads = [Thread(target=server.run, daemon=True), Thread(target=work, daemon=True)]
    try:
        for thread in threads:
            thread.start()
        deadline = monotonic() + 20
        while not server.started:
            if not threads[0].is_alive() or monotonic() > deadline:
                raise RuntimeError("isolated service did not start")
            sleep(0.02)
        # Request lines go to the run folder; only the result belongs on the screen.
        requests = logging.getLogger("flowtrace")
        lines = logging.FileHandler(run / "requests.log", encoding="utf-8")
        lines.setFormatter(requests.handlers[0].formatter)
        requests.handlers = [lines]
        yield run, config, engine
    finally:
        stopped.set()
        server.should_exit = True
        for thread in threads:
            thread.join(timeout=15)
        engine.dispose()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serve", action="store_true")
    parser.add_argument("--origin", action="append", default=[])
    parser.add_argument("--stop", action="store_true", help="stop the throwaway cluster")
    parser.add_argument("--pytest", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    if args.stop:
        stop_cluster()
        return 0
    if args.pytest is not None:
        env = dict(
            os.environ,
            PYTHONPATH=str(ROOT / "server/src"),
            FLOWTRACE_ENVIRONMENT="test",
            FLOWTRACE_TEST_DATABASE_URL=database(),
        )
        return subprocess.run(
            [sys.executable, "-m", "pytest", *args.pytest], cwd=ROOT / "server", env=env
        ).returncode
    with service(args.origin) as (run, config, _engine):
        if args.serve:
            print(run / "config.json", flush=True)
            while not (run / "stop").exists():
                sleep(0.5)
            return 0
        env = dict(os.environ, FLOWTRACE_PEOPLE_QA_FILE=str(run / "config.json"))
        env.pop("FLOWTRACE_DATABASE_URL")
        return subprocess.run(
            [
                str(FLUTTER), "--no-version-check", "test", "--no-pub",
                "test/live/people_http_test.dart", "--reporter=expanded",
            ],
            cwd=ROOT / "apps/flowtrace",
            env=env,
        ).returncode  # fmt: skip


if __name__ == "__main__":
    raise SystemExit(main())
