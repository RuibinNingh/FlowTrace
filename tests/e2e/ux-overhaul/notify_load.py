"""Loopback-only 200-session notification soak. Requires a dedicated disposable test DB."""

import asyncio
import gc
import json
import os
import socket
import sys
from contextlib import AsyncExitStack
from time import monotonic
from uuid import uuid4

import httpx
import uvicorn
from alembic import command
from flowtrace_server.auth.service import create_user, issue_session, secret
from flowtrace_server.config import Settings
from flowtrace_server.main import create_app
from flowtrace_server.persistence.database import migration_config
from flowtrace_server.persistence.testing import require_isolated_database
from sqlalchemy.orm import Session


def memory_mib():
    if sys.platform == "win32":
        import ctypes

        k = ctypes.windll.kernel32
        k.GetCurrentProcess.restype = ctypes.c_void_p
        counters = (ctypes.c_size_t * 10)()
        ok = ctypes.windll.psapi.GetProcessMemoryInfo(
            ctypes.c_void_p(k.GetCurrentProcess()),
            ctypes.byref(counters),
            ctypes.sizeof(counters),
        )
        if ok:
            return round(counters[2] / 1048576, 2)
    return None


async def run():
    url = os.environ["FLOWTRACE_TEST_DATABASE_URL"]
    parsed = require_isolated_database(url, os.environ["FLOWTRACE_ENVIRONMENT"])
    assert not parsed.query and parsed.database == "flowtrace_test_ux_live"
    app = create_app(Settings(_env_file=None, environment="test", database_url=url))
    engine = app.state.engine
    with engine.begin() as conn:
        config = migration_config()
        config.attributes["connection"] = conn
        command.upgrade(config, "head")
    with Session(engine) as session:
        user = create_user(session, "load_" + uuid4().hex, secret())
        headers = [
            {
                "Authorization": "Bearer "
                + issue_session(session, user, uuid4(), "test", "api_native")[1][
                    "access_token"
                ]
            }
            for _ in range(200)
        ]
        session.commit()
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
        latencies = []

        async def timed(scope, receive, send):
            start = monotonic()

            async def observe(message):
                if message["type"] == "http.response.start":
                    latencies.append(monotonic() - start)
                await send(message)

            await app(scope, receive, observe)

        config = uvicorn.Config(
            timed, log_level="warning", access_log=False, timeout_keep_alive=20
        )
        server = uvicorn.Server(config)
        main = asyncio.create_task(server.serve(sockets=[sock]))
        while not server.started:
            if main.done():
                await main
            await asyncio.sleep(0.02)
        try:
            # Match independent devices and isolate client queueing time from the
            # time spent by the ASGI application serving each wait.
            async with AsyncExitStack() as stack:
                clients = [
                    await stack.enter_async_context(
                        httpx.AsyncClient(
                            base_url=f"http://127.0.0.1:{port}",
                            timeout=35,
                            trust_env=False,
                        )
                    )
                    for _ in range(20)
                ]

                async def probe(index, after=None):
                    params = {} if not after else {"after": after, "timeout": 8}
                    response = await clients[index % len(clients)].get(
                        "/api/v1/sync/notify", headers=headers[index], params=params
                    )
                    assert response.status_code == 200, response.status_code
                    assert not response.json()["changed"]
                    return response.json()["token"]

                tokens = await asyncio.gather(*(probe(i) for i in range(200)))
                for iteration in range(4):
                    start = monotonic()
                    latencies.clear()
                    tasks = [
                        asyncio.create_task(probe(i, t)) for i, t in enumerate(tokens)
                    ]
                    peak = 0
                    while not all(t.done() for t in tasks):
                        peak = max(peak, len(app.state.sync_waiters))
                        await asyncio.sleep(0.05)
                    assert await asyncio.gather(*tasks) == tokens
                    gc.collect()
                    print(
                        json.dumps(
                            {
                                "iteration": iteration,
                                "peak": peak,
                                "max_asgi_seconds": round(max(latencies), 3),
                                "seconds": round(monotonic() - start, 3),
                                "waiters": len(app.state.sync_waiters),
                                "checked_out": engine.pool.checkedout(),
                                "working_set_mib": memory_mib(),
                            }
                        ),
                        flush=True,
                    )
                    assert peak == 200 and not app.state.sync_waiters
        finally:
            server.should_exit = True
            await main


if __name__ == "__main__":
    asyncio.run(run())
