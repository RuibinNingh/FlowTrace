"""A signed-in user asks why their own requests failed."""

from datetime import datetime
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, Request
from pydantic import Field

from flowtrace_server.api.schemas import StrictModel
from flowtrace_server.auth.dependencies import Principal, get_principal
from flowtrace_server.diagnostics.policy import current_policy
from flowtrace_server.diagnostics.store import find_requests

router = APIRouter(prefix="/api/v1/diagnostics", tags=["diagnostics"])


class ProblemLookup(StrictModel):
    request_ids: Annotated[list[UUID], Field(min_length=1, max_length=20)]


class ProblemRecord(StrictModel):
    request_id: UUID
    timestamp: datetime
    event: str
    method: str | None = None
    route: str | None = None
    status_code: int | None = None
    code: str | None = None
    error_type: str | None = None
    cause_type: str | None = None
    sqlstate: str | None = None
    constraint: str | None = None
    frames: list[str] = []
    operation_id: UUID | None = None
    duration_ms: float | None = None


class ProblemRecords(StrictModel):
    # False when collection is off or unreadable: "nothing found" would mislead.
    available: bool
    records: list[ProblemRecord]


@router.post("/lookup", response_model=ProblemRecords, operation_id="diagnostics_lookup")
def lookup(
    body: ProblemLookup, request: Request, principal: Principal = Depends(get_principal)
) -> ProblemRecords:
    policy = current_policy()
    if policy is None or not policy.settled():
        return ProblemRecords(available=False, records=[])
    try:
        found = find_requests(policy.directory, frozenset(map(str, body.request_ids)))
    except OSError:
        return ProblemRecords(available=False, records=[])
    # Someone else's request looks exactly like one that never existed.
    mine = [r for r in found if r.get("user_id") == str(principal.user_id)]
    return ProblemRecords(
        available=True,
        records=[
            ProblemRecord(**{k: v for k, v in r.items() if k in ProblemRecord.model_fields})
            for r in mine[-100:]
        ],
    )
