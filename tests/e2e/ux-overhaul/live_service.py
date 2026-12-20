"""Run a synthetic QA service with the ordinary API, worker and sealed Web client.

Requires an isolated loopback test database and owned, ignored evidence paths.
The per-run credentials never go into the checkout or the web document root.
"""

import argparse
import hashlib
import json
import os
import threading
from datetime import datetime
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from uuid import uuid4
from zoneinfo import ZoneInfo

import uvicorn
from alembic import command
from flowtrace_server.auth.service import create_user, secret
from flowtrace_server.config import Settings
from flowtrace_server.main import create_app
from flowtrace_server.persistence.database import migration_config
from flowtrace_server.persistence.testing import require_isolated_database
from flowtrace_server.worker.runtime import Worker
from openpyxl import Workbook
from sqlalchemy.orm import Session

ROOT = Path(__file__).resolve().parents[3]
PRIVATE = ROOT / "work" / "ux-delivery"
SITE = "http://127.0.0.1:18250"
API = "http://127.0.0.1:18080"


class Static(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def log_message(self, format, *args):
        pass


def make_file(destination, run):
    book = Workbook()
    sheet = book.active
    fields = [
        "ID",
        "时间",
        "账本",
        "分类",
        "二级分类",
        "类型",
        "金额",
        "币种",
        "账户1",
        "账户2",
        "备注",
        "已报销",
        "手续费",
        "优惠券",
        "记账者",
        "账单标记",
        "标签",
        "账单图片",
        "关联账单",
    ]
    sheet.append(fields)
    day = datetime.now(ZoneInfo("Asia/Shanghai")).date().isoformat()
    for i in range(105):
        kind = "支出" if i < 100 else "收入" if i < 102 else "退款"
        parent = "工作" if kind == "收入" else ("出行" if 50 <= i < 100 else "餐饮")
        child = {"餐饮": "午餐", "出行": "地铁", "工作": "工资"}[parent]
        value = {"支出": "12.34", "收入": "2500.00", "退款": "1.20"}[kind]
        record = {
            "ID": f"qa-{run}-{i}",
            "时间": f"{day} 11:{i // 60:02}:{i % 60:02}",
            "账本": "合成来源",
            "分类": parent,
            "二级分类": child,
            "类型": kind,
            "金额": value,
            "币种": "CNY",
            "备注": f"联调{kind}{i:03}",
            "关联账单": f"qa-{run}-{i - 102}" if kind == "退款" else "",
        }
        sheet.append([record.get(key, "") for key in fields])
    book.save(destination)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--build", required=True, type=Path)
    args = parser.parse_args()
    build = args.build.resolve(strict=True)
    if not build.is_relative_to(ROOT / "outputs/validation/ux-delivery/builds"):
        raise ValueError("owned build required")
    if not (build / "flowtrace-release.json").is_file():
        raise ValueError("sealed build required")
    url = os.environ["FLOWTRACE_TEST_DATABASE_URL"]
    parsed = require_isolated_database(url, os.environ["FLOWTRACE_ENVIRONMENT"])
    if (
        parsed.query
        or parsed.database != "flowtrace_test_ux_live"
        or parsed.host != "127.0.0.1"
    ):
        raise ValueError("dedicated UX loopback test database required")
    PRIVATE.mkdir(parents=True, exist_ok=True)
    settings = Settings(
        _env_file=None,
        database_url=url,
        environment="test",
        log_level="WARNING",
        cors_origins=[SITE],
        data_directory=PRIVATE / "data",
    )
    app = create_app(settings)
    engine = app.state.engine
    with engine.begin() as conn:
        config = migration_config()
        config.attributes["connection"] = conn
        command.upgrade(config, "head")
    run = uuid4().hex[:12]
    with Session(engine) as session:
        for suffix in ("web", "sync", "mobile", "windows"):
            credentials = {"username": f"ux_{suffix}_{run}", "password": secret()}
            create_user(session, **credentials)
            (PRIVATE / f"qa-{suffix}.json").write_text(
                json.dumps(
                    {
                        **credentials,
                        "server": API,
                        "site": SITE,
                        "run": run,
                        "sha256": hashlib.sha256(
                            (build / "main.dart.js").read_bytes()
                        ).hexdigest(),
                    }
                ),
                encoding="utf-8",
            )
        session.commit()
    make_file(PRIVATE / "QianJi_105.xlsx", run)
    client = ThreadingHTTPServer(
        ("127.0.0.1", 18250), partial(Static, directory=str(build))
    )
    server = uvicorn.Server(
        uvicorn.Config(
            app,
            host="127.0.0.1",
            port=18080,
            access_log=False,
            log_level="warning",
            timeout_graceful_shutdown=3,
        )
    )
    worker = Worker(engine, settings)
    stop = PRIVATE / ("stop-" + run)
    finished = threading.Event()

    def process():
        try:
            while not finished.is_set() and not stop.exists():
                worker.run_once()
                finished.wait(0.5)
        finally:
            server.should_exit = True

    background = threading.Thread(target=process, daemon=True)
    background.start()
    threading.Thread(target=client.serve_forever, daemon=True).start()
    print("synthetic QA ready", run, flush=True)
    try:
        server.run()
    finally:
        finished.set()
        client.shutdown()
        client.server_close()
        background.join(timeout=6)
        worker.close()
        engine.dispose()


if __name__ == "__main__":
    main()
