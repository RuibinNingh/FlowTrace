"""``/mcp``: key check and limits first, then the MCP SDK, then one tool call.

The SDK's own authorization settings stay off. They would advertise OAuth and
send clients looking for a login page that does not exist.
"""

import logging
from collections import OrderedDict, deque
from contextlib import asynccontextmanager
from time import monotonic
from uuid import UUID

from mcp.server.lowlevel.server import Server
from mcp.server.streamable_http_manager import StreamableHTTPSessionManager
from mcp.server.transport_security import TransportSecuritySettings
from mcp_types import ListToolsResult
from sqlalchemy.orm import Session
from starlette.concurrency import run_in_threadpool
from starlette.requests import Request
from starlette.routing import Route
from starlette.types import Receive, Scope, Send

from flowtrace_server import __version__
from flowtrace_server.ai_access.service import authenticate_key
from flowtrace_server.ai_access.tools import (
    INSTRUCTIONS,
    TOOLS,
    available_tools,
    call_tool,
    failure,
)
from flowtrace_server.api.errors import error_response
from flowtrace_server.auth.dependencies import Principal, access_from_request
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.diagnostics import event

REQUESTS_PER_MINUTE = 60
CONCURRENT_REQUESTS = 2
FAILURES_PER_MINUTE = 20
MAX_TRACKED = 4096

# The SDK may log request content, such as notes, when something goes wrong.
logging.getLogger("mcp").setLevel(logging.CRITICAL + 1)


class Window:
    """At most ``limit`` events a minute for each key, in this process."""

    def __init__(self, limit: int, clock=monotonic):
        self.limit, self.clock = limit, clock
        self.events: OrderedDict[object, deque[float]] = OrderedDict()

    def allow(self, key: object) -> bool:
        stamp = self.clock()
        events = self.events.setdefault(key, deque())
        self.events.move_to_end(key)
        while len(self.events) > MAX_TRACKED:
            self.events.popitem(last=False)
        while events and events[0] <= stamp - 60:
            events.popleft()
        if len(events) >= self.limit:
            return False
        events.append(stamp)
        return True


async def _list_tools(ctx, params) -> ListToolsResult:
    return ListToolsResult(tools=available_tools(ctx.request.scope["flowtrace.principal"]))


async def _call_tool(ctx, params):
    scope = ctx.request.scope
    started = monotonic()

    def run():
        try:
            with Session(scope["flowtrace.engine"], expire_on_commit=False) as session:
                result = call_tool(
                    session, scope["flowtrace.principal"], params.name, params.arguments
                )
        except Exception as error:  # Never let the SDK describe or log an unexpected error.
            event("request_failed", code="internal_error", error=error)
            result = failure("internal_error", "服务处理失败，请稍后再试。")
        event(
            "mcp_tool",
            tool=params.name if params.name in TOOLS else None,
            code="tool_failed" if result.is_error else None,
            duration_ms=round((monotonic() - started) * 1000, 3),
        )
        return result

    return await run_in_threadpool(run)


class McpEndpoint:
    """One ASGI app, usable only while ``running`` is active."""

    def __init__(self, engine, allowed_origins: list[str]):
        self.engine = engine
        self.allowed_origins = allowed_origins
        self.manager: StreamableHTTPSessionManager | None = None
        self.requests = Window(REQUESTS_PER_MINUTE)
        self.failures = Window(FAILURES_PER_MINUTE)
        self.active: dict[UUID, int] = {}
        self.route = Route("/mcp", self, include_in_schema=False)

    @asynccontextmanager
    async def running(self):
        server = Server(
            "flowtrace",
            title="流迹",
            version=__version__,
            instructions=INSTRUCTIONS,
            on_list_tools=_list_tools,
            on_call_tool=_call_tool,
        )
        manager = StreamableHTTPSessionManager(
            server,
            json_response=True,
            stateless=True,
            # TrustedHostMiddleware has already checked the host name.
            security_settings=TransportSecuritySettings(
                validate_host=False, allowed_origins=self.allowed_origins
            ),
            max_request_body_size=1024 * 1024,
        )
        async with manager.run():
            self.manager = manager
            try:
                yield
            finally:
                self.manager = None

    def _authenticate(self, raw: str) -> Principal:
        with Session(self.engine, expire_on_commit=False) as session:
            principal = authenticate_key(session, raw)
            session.commit()
            return principal

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        scope["route"] = self.route  # Only FastAPI routes set this for the request log.
        request = Request(scope)
        if self.manager is None or self.engine is None:
            await error_response(503, "service_unavailable", "服务暂不可用")(scope, receive, send)
            return
        try:
            principal = await run_in_threadpool(self._authenticate, access_from_request(request))
        except ApiError as error:
            # Only failures are limited by address, so people who share one keep access.
            address = request.client.host if request.client else ""
            if not self.failures.allow(address):
                await self._busy(scope, receive, send)
                return
            response = error_response(error.status, error.code, "密钥无效、已停用或已过期")
            response.headers["WWW-Authenticate"] = "Bearer"
            await response(scope, receive, send)
            return
        key = principal.session_id
        if self.active.get(key, 0) >= CONCURRENT_REQUESTS or not self.requests.allow(key):
            await self._busy(scope, receive, send)
            return
        self.active[key] = self.active.get(key, 0) + 1
        try:
            scope["flowtrace.principal"] = principal
            scope["flowtrace.engine"] = self.engine
            await self.manager.handle_request(scope, receive, send)
        finally:
            self.active[key] -= 1
            if not self.active[key]:
                del self.active[key]

    @staticmethod
    async def _busy(scope: Scope, receive: Receive, send: Send) -> None:
        response = error_response(429, "rate_limited", "请求太频繁，请稍后再试")
        response.headers["Retry-After"] = "60"
        await response(scope, receive, send)
