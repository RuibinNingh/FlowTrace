"""Serve the ordinary API and web client on loopback with a synthetic ledger, then run a browser script.

Usage (from the repository root, isolated test database in FLOWTRACE_TEST_DATABASE_URL):
    server/.venv/Scripts/python.exe tests/e2e/feature-upgrade/live_service.py BUILD [script arguments]
"""

import json
import os
import subprocess
import sys
import threading
from datetime import date, timedelta
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from uuid import uuid4

import uvicorn
from alembic import command
from sqlalchemy import create_engine, text
from sqlalchemy.engine import make_url
from sqlalchemy.orm import Session

ROOT = Path(__file__).resolve().parents[3]
sys.path[:0] = [str(ROOT / "server/tests"), str(ROOT / "server/tests/ai_access")]

from ai_helpers import applied, category  # noqa: E402
from flowtrace_server.auth.models import User  # noqa: E402
from flowtrace_server.config import Settings  # noqa: E402
from flowtrace_server.main import create_app  # noqa: E402
from flowtrace_server.persistence.database import migration_config  # noqa: E402
from flowtrace_server.persistence.testing import require_isolated_database  # noqa: E402
from sync.helpers import account, actor, money  # noqa: E402

SITE, API = 18250, 18080


class Static(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def log_message(self, format, *args):
        pass


def main():
    build = Path(sys.argv[1]).resolve(strict=True)
    if not build.is_relative_to(ROOT / "work") or not (build / "flowtrace-release.json").is_file():
        raise SystemExit("a sealed build inside work/ is required")
    base = os.environ["FLOWTRACE_TEST_DATABASE_URL"]
    require_isolated_database(base, os.environ["FLOWTRACE_ENVIRONMENT"])
    name = "flowtrace_test_fu_" + uuid4().hex[:8]
    admin = create_engine(base, isolation_level="AUTOCOMMIT")
    with admin.connect() as connection:
        connection.execute(text(f'CREATE DATABASE "{name}"'))
    admin.dispose()
    url = make_url(base).set(database=name).render_as_string(hide_password=False)
    app = create_app(
        Settings(
            _env_file=None,
            database_url=url,
            environment="test",
            log_level="WARNING",
            cors_origins=[f"http://127.0.0.1:{SITE}"],
        )
    )
    engine = app.state.engine
    with engine.begin() as connection:
        config = migration_config()
        config.attributes["connection"] = connection
        command.upgrade(config, "head")
    owner = actor(engine)
    cash = account(engine, owner)
    food, ride = category(engine, owner, "餐饮"), category(engine, owner, "交通")
    last = date.today().replace(day=1) - timedelta(days=5)
    for kind, day, amount, note in (
        (food, last, "13800", "火锅"),
        (food, last, "2600", "早午餐"),
        (ride, last, "12000", "高铁"),
    ):
        applied(
            engine,
            owner,
            "bill",
            {
                "book_id": str(owner.book_id),
                "bill_type": "expense",
                "category_id": str(kind),
                "account_id": str(cash),
                "money": money(amount),
                "business_date": day.isoformat(),
                "business_timezone": "Asia/Shanghai",
                "note": note,
            },
        )
    with Session(engine) as session:
        username = session.get(User, owner.principal.user_id).username
    site = ThreadingHTTPServer(("127.0.0.1", SITE), partial(Static, directory=str(build)))
    server = uvicorn.Server(
        uvicorn.Config(app, host="127.0.0.1", port=API, access_log=False, log_level="warning")
    )
    threading.Thread(target=site.serve_forever, daemon=True).start()
    running = threading.Thread(target=server.run, daemon=True)
    running.start()
    try:
        return subprocess.run(
            ["node", str(Path(__file__).with_name("live_check.cjs")), *sys.argv[2:]],
            env={
                **os.environ,
                # Passed in memory only; both belong to this throwaway database.
                "FT_QA": json.dumps(
                    {
                        "username": username,
                        "password": "Synthetic-password-2026-only",
                        "server": f"http://127.0.0.1:{API}",
                        "site": f"http://127.0.0.1:{SITE}",
                    }
                ),
            },
            timeout=280,
        ).returncode
    finally:
        server.should_exit = True
        running.join(8)
        site.shutdown()
        engine.dispose()


if __name__ == "__main__":
    sys.exit(main())
