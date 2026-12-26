from collections import defaultdict
from datetime import date
from typing import Annotated, Literal
from uuid import UUID

from fastapi import APIRouter, Depends, Query, Request
from pydantic import Field, field_validator
from sqlalchemy import select
from sqlalchemy.orm import Session

from flowtrace_server.api.schemas import ErrorResponse, StrictModel
from flowtrace_server.auth.dependencies import authenticated_request, get_session
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.service import assert_active_principal
from flowtrace_server.domain.money import parse_minor
from flowtrace_server.people.models import BookDeparture, DepartedBill
from flowtrace_server.people.schemas import DepartureInfo
from flowtrace_server.sync.common import run_transaction

from .departures import departure_candidates, start_departure
from .membership import book_grant, lock_scope_set
from .models import BookMembership

router = APIRouter(prefix="/api/v1/books", tags=["book-departures"])


class ExistingBook(StrictModel):
    book_id: UUID


class NewBook(StrictModel):
    new_book_id: UUID
    name: str = Field(min_length=1, max_length=80)

    @field_validator("name")
    @classmethod
    def validate_name(cls, value):
        if not value.strip() or any(ord(char) < 32 for char in value):
            raise ValueError("text_invalid")
        return value.strip()


class ReturnBills(StrictModel):
    then: Literal["return"]
    target: ExistingBook | NewBook


class WipeBills(StrictModel):
    then: Literal["wipe"]
    password: str = Field(min_length=1, max_length=256, repr=False)


class DepartureTotal(StrictModel):
    bill_type: str
    currency: str
    currency_scale: int
    amount_minor: str


class LeavePreview(StrictModel):
    bill_count: int
    totals: list[DepartureTotal]


class SnapshotBill(StrictModel):
    id: UUID
    bill_id: UUID
    business_date: date
    data: dict
    person_name: str | None


class SnapshotPage(StrictModel):
    items: list[SnapshotBill]
    next: UUID | None


@router.get("/{book_id}/leave/preview", response_model=LeavePreview)
def leave_preview(book_id: UUID, request: Request, session: Session = Depends(get_session)):
    principal = authenticated_request(session, request)

    def read():
        assert_active_principal(session, principal, lock=False)
        book_grant(session, principal, book_id)
        member = session.get(BookMembership, (book_id, principal.user_id))
        totals, count = defaultdict(int), 0
        for bill in departure_candidates(session, member):
            money = bill.payload["money"]
            totals[(bill.payload["bill_type"], money["currency"], money["currency_scale"])] += (
                parse_minor(money["amount_minor"])
            )
            count += 1
        return {
            "bill_count": count,
            "totals": [
                {
                    "bill_type": kind,
                    "currency": currency,
                    "currency_scale": scale,
                    "amount_minor": str(amount),
                }
                for (kind, currency, scale), amount in sorted(totals.items())
            ],
        }

    return run_transaction(session, read, repeatable=True)


@router.post(
    "/{book_id}/leave",
    status_code=202,
    response_model=DepartureInfo,
    responses={429: {"model": ErrorResponse}},
)
def leave(
    book_id: UUID,
    body: Annotated[ReturnBills | WipeBills, Field(discriminator="then")],
    request: Request,
    session: Session = Depends(get_session),
):
    principal = authenticated_request(session, request)
    assert_active_principal(session, principal)
    book_grant(session, principal, book_id)
    scopes = {book_id, principal.user_id}
    kwargs = {}
    if isinstance(body, WipeBills):
        kwargs["password"] = body.password
    elif isinstance(body.target, ExistingBook):
        if session.get(BookMembership, (body.target.book_id, principal.user_id)) is None:
            raise ApiError("leave_target_invalid", 422)
        kwargs["target_id"] = body.target.book_id
        scopes.add(body.target.book_id)
    else:
        kwargs.update(new_id=body.target.new_book_id, new_name=body.target.name)
    lock_scope_set(session, scopes)
    book_grant(session, principal, book_id)
    membership = session.get(BookMembership, (book_id, principal.user_id))
    record = start_departure(session, membership, actor=principal.user_id, mode=body.then, **kwargs)
    result = {
        key: getattr(record, key) for key in ("id", "user_id", "state", "bill_count", "finished_at")
    }
    session.commit()
    return result


@router.get("/{book_id}/departures/{departure_id}/bills", response_model=SnapshotPage)
def snapshots(
    book_id: UUID,
    departure_id: UUID,
    request: Request,
    after: UUID | None = None,
    limit: int = Query(1000, ge=1, le=1000),
    session: Session = Depends(get_session),
):
    principal = authenticated_request(session, request)

    def read():
        assert_active_principal(session, principal, lock=False)
        book_grant(session, principal, book_id)
        departure = session.get(BookDeparture, departure_id)
        if departure is None or departure.book_id != book_id:
            raise ApiError("not_found", 404)
        query = select(DepartedBill).where(
            DepartedBill.book_id == book_id,
            DepartedBill.departure_id == departure_id,
        )
        if after is not None:
            if after.int > departure.bill_count:
                raise ApiError("validation_error", 422)
            query = query.where(DepartedBill.position > after.int)
        rows = list(session.scalars(query.order_by(DepartedBill.position).limit(limit + 1)))
        return {
            "items": [
                {
                    key: getattr(row, key)
                    for key in (
                        "id",
                        "bill_id",
                        "business_date",
                        "data",
                        "person_name",
                    )
                }
                for row in rows[:limit]
            ],
            "next": UUID(int=rows[limit - 1].position)
            if rows and (len(rows) > limit or departure.state == "running")
            else None,
        }

    return run_transaction(session, read, repeatable=True)
