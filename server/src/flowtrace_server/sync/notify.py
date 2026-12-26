"""Permission-scoped wakeups. A token is never a pull cursor or an access grant."""

import asyncio
from hashlib import sha256
from time import monotonic
from typing import Annotated
from uuid import UUID

from fastapi import Query, Request
from pydantic import BaseModel
from sqlalchemy import select
from sqlalchemy.orm import Session
from starlette.concurrency import run_in_threadpool

from flowtrace_server.api.errors import ServiceUnavailable
from flowtrace_server.auth.dependencies import Principal, access_from_request
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.models import User, UserSession
from flowtrace_server.auth.service import digest, now, validate_session
from flowtrace_server.books.models import Book, BookMembership, SyncScope
from flowtrace_server.people.models import PersonState
from flowtrace_server.people.service import profile_versions
from flowtrace_server.persistence.models import ServerState

from .models import SyncClient


class Notification(BaseModel):
    changed: bool
    token: str


def _batch(engine, keys: set[str]):
    """One coherent read for a burst of waiters. Never send a shared vector to a caller."""
    with Session(engine) as session:
        session.connection(execution_options={"isolation_level": "REPEATABLE READ"})
        state = session.get(ServerState, 1)
        if state is None:
            raise ServiceUnavailable
        records = session.execute(
            select(UserSession, User.enabled, User.profile_version, SyncClient)
            .join(User, UserSession.user_id == User.id)
            .outerjoin(
                SyncClient,
                (SyncClient.user_id == UserSession.user_id)
                & (SyncClient.client_id == UserSession.client_id),
            )
            .where(UserSession.access_hash.in_(keys))
        ).all()
        users = {row.user_id for row, _, _, _ in records}
        versions = (SyncScope.id, SyncScope.permission_version, SyncScope.revision)
        private = (
            select(SyncScope.id.label("owner"), *versions, PersonState.revision)
            .outerjoin(PersonState, PersonState.user_id == SyncScope.id)
            .where(SyncScope.id.in_(users), SyncScope.kind == "user")
        )
        books = (
            select(BookMembership.user_id, *versions, Book.people_version)
            .join(Book, Book.id == BookMembership.book_id)
            .join(SyncScope, SyncScope.book_id == Book.id)
            .where(
                BookMembership.user_id.in_(users),
                BookMembership.active.is_(True),
                Book.deleted.is_(False),
            )
        )
        scopes = {user: [] for user in users}
        book_ids = set()
        for user, scope, permission, revision, people in session.execute(private.union_all(books)):
            scopes[user].append((scope, permission, revision, people or 0))
            if user != scope:
                book_ids.add(scope)
        profiles = dict(session.execute(profile_versions(book_ids)).all())
        result = {}
        stamp = now()
        for row, enabled, profile, client in records:
            principal = Principal(row.user_id, row.id, row.client_id, row.purpose, frozenset())
            try:
                validate_session(principal, enabled, row, stamp)
                if row.purpose not in {"api_native", "api_web"}:
                    raise ApiError("session_purpose_invalid", 403)
                expired = client is not None and (
                    client.frozen
                    or client.valid_until <= stamp
                    or client.sync_epoch != state.sync_epoch
                )
                vector = sha256(row.id.bytes + state.sync_epoch.bytes)
                vector.update(str(profile).encode("ascii"))
                for scope, permission, revision, people in sorted(scopes[row.user_id]):
                    vector.update(scope.bytes)
                    vector.update(
                        f"{permission}:{revision}:{people}:{profiles.get(scope, 0)};".encode(
                            "ascii"
                        )
                    )
                result[row.access_hash] = (row.id, state.sync_epoch, vector.hexdigest(), expired)
            except ApiError as error:
                result[row.access_hash] = (error.code, error.status)
        return result


class _Batch:
    def __init__(self, state):
        self.keys: set[str] = set()
        self.state = state
        self.task = asyncio.create_task(self._read())

    async def _read(self):
        # Coalesce concurrent connections without keeping a database connection
        # open during the wait. Never cache a result across different probes.
        await asyncio.sleep(0.025)
        if self.state.notify_batch is self:
            self.state.notify_batch = None
        return await run_in_threadpool(_batch, self.state.engine, self.keys)


async def _probe(request: Request, epoch: UUID | None) -> tuple[UUID, UUID, str]:
    state = request.app.state
    if state.engine is None:
        raise ServiceUnavailable
    key = digest(access_from_request(request))
    batch = getattr(state, "notify_batch", None)
    if batch is None or len(batch.keys) >= 512:
        batch = state.notify_batch = _Batch(state)
    batch.keys.add(key)
    records = await asyncio.shield(batch.task)
    record = records.get(key)
    if record is None:
        raise ApiError("authentication_required", 401)
    if len(record) == 2:
        raise ApiError(*record)
    session_id, actual, token, expired = record
    if epoch is not None and actual != epoch:
        raise ApiError("epoch_changed", 409)
    if expired:
        raise ApiError("resync_required", 410)
    return session_id, actual, token


async def notify_route(
    request: Request,
    after: Annotated[str | None, Query(pattern=r"^[0-9a-f]{64}$")] = None,
    timeout: Annotated[int, Query(ge=0, le=30)] = 25,
    sync_epoch: UUID | None = None,
) -> Notification:
    """Wait for changes to the current user's visible scope vector."""
    if len(request.query_params) != len(request.query_params.multi_items()) or set(
        request.query_params
    ) - {"after", "timeout", "sync_epoch"}:
        raise ApiError("validation_error", 422)
    deadline = monotonic() + timeout
    session_id, epoch, token = await _probe(request, sync_epoch)
    if after != token or timeout == 0:
        return Notification(changed=after is not None and after != token, token=token)
    # Admission and release run on the ASGI loop, with no await in between
    # lookup and insertion. Do not occupy a worker while a request sleeps.
    waiters = request.app.state.sync_waiters
    if session_id in waiters:
        return Notification(changed=False, token=token)
    waiters.add(session_id)
    try:
        while (remaining := deadline - monotonic()) > 0:
            await asyncio.sleep(min(0.7, remaining))
            if await request.is_disconnected():
                break
            current, _, token = await _probe(request, epoch)
            if current != session_id:
                raise ApiError("session_invalid", 401)
            if token != after:
                return Notification(changed=True, token=token)
        return Notification(changed=False, token=token)
    finally:
        waiters.discard(session_id)
