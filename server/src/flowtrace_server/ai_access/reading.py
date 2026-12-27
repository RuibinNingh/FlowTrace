"""Read-only answers for AI tools.

Ledger queries use ``authorize_scope`` or ``visible_scopes``. Private favours
require an independent grant. Amounts leave as decimal text.
"""

from datetime import timedelta
from uuid import UUID

from sqlalchemy import select
from sqlalchemy.orm import Session

from flowtrace_server.ai_access.permissions import FAVORS_READ
from flowtrace_server.assets import configuration as config
from flowtrace_server.assets.service import read_history, read_overview
from flowtrace_server.auth.dependencies import Principal
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.models import User
from flowtrace_server.auth.service import assert_active_principal, now
from flowtrace_server.books.models import Book, BookMembership
from flowtrace_server.books.permissions import authorize_scope
from flowtrace_server.domain import search
from flowtrace_server.domain.calendar_rules import business_date
from flowtrace_server.domain.money import DomainError, Money, parse_display
from flowtrace_server.domain.timezone_rules import instant_business_date
from flowtrace_server.people.models import Favor, Person
from flowtrace_server.profiles.service import user_name
from flowtrace_server.reports.service import read_book_report
from flowtrace_server.sync.attribution import rights
from flowtrace_server.sync.common import (
    CURRENCY_SCALES,
    run_transaction,
    visible_entity,
    visible_scopes,
)
from flowtrace_server.sync.models import SyncEntity
from flowtrace_server.sync.projections import account_links

MAX_SCANNED_BILLS = 50000


def _snapshot(session: Session, principal: Principal, callback):
    def read():
        assert_active_principal(session, principal, lock=False)
        return callback()

    return run_transaction(session, read, repeatable=True)


def _money(value: dict | None) -> dict | None:
    return value and {"amount": Money.from_json(value).display(), "currency": value["currency"]}


def _decimal(minor: str | int | None, currency: str) -> str | None:
    return (
        None if minor is None else Money(currency, CURRENCY_SCALES[currency], int(minor)).display()
    )


def _decimals(values: dict | None, currency: str) -> dict | None:
    """``{"income_minor": "100"}`` becomes ``{"income": "1.00"}``."""
    return values and {
        key.removesuffix("_minor"): _decimal(value, currency) if key.endswith("_minor") else value
        for key, value in values.items()
    }


def _after(day: str) -> str:
    try:
        return (business_date(day) + timedelta(days=1)).isoformat()
    except (DomainError, OverflowError):
        raise ApiError("date_invalid", 422) from None


def _books(session: Session, principal: Principal) -> list[tuple[Book, str]]:
    allowed = [
        scope.book_id for scope in visible_scopes(session, principal) if scope.kind == "book"
    ]
    return [
        (book, role)
        for book, role in session.execute(
            select(Book, BookMembership.role)
            .join(BookMembership, BookMembership.book_id == Book.id)
            .where(Book.id.in_(allowed), BookMembership.user_id == principal.user_id)
            .order_by(Book.created_at, Book.id)
        )
    ]


def _book(session: Session, principal: Principal, book_id: UUID) -> Book:
    if authorize_scope(session, principal, book_id).scope.kind != "book":
        raise ApiError("scope_forbidden", 403)
    return session.get(Book, book_id)


def _entities(session: Session, scope_ids, *types: str) -> list[SyncEntity]:
    return list(
        session.scalars(
            select(SyncEntity)
            .where(
                SyncEntity.scope_id.in_(scope_ids),
                SyncEntity.entity_type.in_(types),
                SyncEntity.deleted.is_(False),
            )
            .order_by(SyncEntity.id)
        )
    )


def _ordered(rows: list[SyncEntity]) -> list[SyncEntity]:
    return sorted(rows, key=lambda row: (row.payload.get("sort_order", 0), row.id))


def _accounts(session: Session, principal: Principal) -> list[SyncEntity]:
    """Accounts whose names and balances this key may see; none without assets.read."""
    if "assets.read" not in principal.grant.permissions:
        return []
    scopes = [scope.id for scope in visible_scopes(session, principal)]
    return _ordered(_entities(session, scopes, "account"))


def list_favors(session: Session, principal: Principal, after: int, limit: int) -> dict:
    def read():
        if not principal.grant or FAVORS_READ not in principal.grant.permissions:
            raise ApiError("tool_unavailable", 403)
        rows = session.execute(
            select(Favor, Person.name)
            .join(Person, Person.id == Favor.person_id)
            .where(
                Favor.user_id == principal.user_id,
                Person.user_id == principal.user_id,
                Favor.deleted.is_(False),
                Favor.revision > after,
            )
            .order_by(Favor.revision, Favor.id)
            .limit(limit + 1)
        ).all()
        return {
            "items": [
                {
                    "person": name,
                    "direction": row.direction,
                    "what": row.what,
                    "day": row.day.isoformat(),
                    "amount": None
                    if row.amount_minor is None
                    else {
                        "amount": Money(
                            row.currency, row.currency_scale, row.amount_minor
                        ).display(),
                        "currency": row.currency,
                    },
                }
                for row, name in rows[:limit]
            ],
            "next": str(rows[limit - 1][0].revision) if len(rows) > limit else None,
        }

    return _snapshot(session, principal, read)


def list_books(session: Session, principal: Principal) -> dict:
    def read():
        stamp = now().isoformat()
        books = _books(session, principal)
        revisions = {
            row.id: str(row.revision)
            for row in _entities(session, [book.id for book, _ in books], "book")
        }
        return {
            "books": [
                {
                    "id": str(book.id),
                    "revision": revisions.get(book.id),
                    "name": book.name,
                    "role": role,
                    "shared": book.shared,
                    "currency": book.currency,
                    "timezone": book.timezone,
                    "month_start_day": book.month_start_day,
                    "today": instant_business_date(stamp, book.timezone),
                }
                for book, role in books
            ]
        }

    return _snapshot(session, principal, read)


def list_catalog(session: Session, principal: Principal, book_id: UUID) -> dict:
    def read():
        _book(session, principal, book_id)
        rows = _ordered(_entities(session, [book_id], "category", "tag"))

        def common(row):
            return {
                "id": str(row.id),
                "revision": str(row.revision),
                "name": row.payload["name"],
                "archived": row.payload.get("archived", False),
            }

        return {
            "book_id": str(book_id),
            "categories": [
                {
                    **common(row),
                    "kind": row.payload["kind"],
                    "parent_id": row.payload.get("parent_id"),
                }
                for row in rows
                if row.entity_type == "category"
            ],
            "tags": [
                {**common(row), "group_id": row.payload.get("group_id")}
                for row in rows
                if row.entity_type == "tag" and row.payload.get("kind", "tag") == "tag"
            ],
            "tag_groups": [
                common(row)
                for row in rows
                if row.entity_type == "tag" and row.payload.get("kind", "tag") == "group"
            ],
        }

    return _snapshot(session, principal, read)


class _Names:
    """Names needed to describe and match bills of the given books."""

    def __init__(self, session: Session, principal: Principal, book_ids):
        rows = _entities(session, book_ids, "category", "tag")
        self.categories = {
            str(row.id): row.payload for row in rows if row.entity_type == "category"
        }
        self.tags = {str(row.id): row.payload["name"] for row in rows if row.entity_type == "tag"}
        self.accounts = {str(row.id): row.payload["name"] for row in _accounts(session, principal)}
        self.session = session
        self.principal = principal
        self.members = {}
        self.scopes = {scope.id for scope in visible_scopes(session, principal)}

    def path(self, category_id: str | None) -> list[str]:
        result: list[str] = []
        while category_id in self.categories and category_id not in result:
            result.append(category_id)
            category_id = self.categories[category_id].get("parent_id")
        return result

    def document(self, payload: dict) -> search.Document:
        path = self.path(payload.get("category_id"))
        return search.Document(
            business_date=payload["business_date"],
            bill_type=payload["bill_type"],
            money=Money.from_json(payload["money"]),
            note=payload.get("note", ""),
            category_names=[self.categories[key]["name"] for key in path],
            tag_names=[self.tags[key] for key in payload.get("tag_ids", []) if key in self.tags],
            account_names=[
                self.accounts[str(key)]
                for field, key in account_links(payload).items()
                if field != "fee.account_id" and str(key) in self.accounts
            ],
            category_path=path,
            tag_ids=payload.get("tag_ids", []),
        )

    def _sources(self, payload: dict) -> list[dict]:
        result = []
        for item in payload.get("allocations", []):
            source = self.session.get(SyncEntity, UUID(item["source_bill_id"]))
            if source is not None and source.scope_id in self.scopes:
                currency = source.payload["money"]["currency"]
                result.append(
                    {
                        "bill_id": item["source_bill_id"],
                        "amount": _decimal(item["source_amount_minor"], currency),
                        "currency": currency,
                    }
                )
        return result

    def _member_name(self, book_id, user_id):
        if user_id is None:
            return None
        member = self.session.get(BookMembership, (book_id, user_id))
        if member is None:
            return None
        user = self.session.get(User, user_id)
        if not member.active and (user is None or not user.erasure_started):
            return member.left_name
        return user_name(user) if user else None

    def _bill_attribution(self, row):
        paid_by = self._member_name(row.scope_id, row.payer_user_id)
        if row.payer_person_id is not None:
            person = self.session.get(Person, row.payer_person_id)
            paid_by = person.name if person else None
        member = self.session.get(BookMembership, (row.scope_id, self.principal.user_id))
        if row.scope_id not in self.members:
            from flowtrace_server.sync.attribution import bill_members

            self.members[row.scope_id] = bill_members(self.session, row.scope_id)
        allowed = rights(self.session, row, members=self.members[row.scope_id])
        writing_key = self.principal.grant
        may_update = writing_key is None or writing_key.may_write("bill", "update")
        can_write = member is not None and member.active and member.role != "viewer"
        return {
            "paid_by": paid_by,
            "recorded_by": self._member_name(row.scope_id, row.recorded_by_user_id),
            "can_change": {
                part: can_write and may_update and allowed.permits(self.principal.user_id, part)
                for part in ("money", "notes")
            },
        }

    def describe(self, row: SyncEntity) -> dict:
        payload = row.payload
        accounts = []
        for field, key in account_links(payload).items():
            name = self.accounts.get(str(key))
            # Say that an account is linked, never which one, when it is not visible.
            accounts.append(
                {"role": field.removesuffix("_id"), "linked": True}
                | ({"id": str(key), "name": name} if name is not None else {})
            )
        category = payload.get("category_id")
        fee = payload.get("fee")
        return {
            **self._bill_attribution(row),
            "id": str(row.id),
            "revision": str(row.revision),
            "book_id": str(row.scope_id),
            "date": payload["business_date"],
            "occurred_at": payload.get("occurred_at"),
            "type": payload["bill_type"],
            "money": _money(payload["money"]),
            "target_money": _money(payload.get("target_money")),
            "fee": _money(fee["money"]) if fee else None,
            "category": category
            and {
                "id": category,
                "name": " / ".join(
                    self.categories[key]["name"] for key in reversed(self.path(category))
                ),
            },
            "tags": [{"id": key, "name": self.tags.get(key)} for key in payload.get("tag_ids", [])],
            "note": payload.get("note", ""),
            "accounts": accounts,
            "image_count": len(payload.get("attachment_ids", [])),
            "source": payload.get("source", "manual"),
            "exchange_rate": (payload.get("reporting") or {}).get("rate"),
            "original_amount": _decimal(
                payload.get("gross_amount_minor"), payload["money"]["currency"]
            ),
            "source_bills": self._sources(payload),
            "reimbursable": payload.get("reimbursement_tracking", False),
            **payload.get("flags", {}),
        }


def _amount(text: str | None, currency: str) -> Money | None:
    if text is None:
        return None
    try:
        return parse_display(text, currency, CURRENCY_SCALES[currency])
    except DomainError:
        raise ApiError("amount_invalid", 422) from None


def search_bills(
    session: Session,
    principal: Principal,
    *,
    text: str,
    book_ids: list[UUID] | None,
    from_date: str | None,
    to_date: str | None,
    types: list[str] | None,
    category_ids: list[UUID] | None,
    tag_ids: list[UUID] | None,
    currency: str | None,
    min_amount: str | None,
    max_amount: str | None,
    offset: int,
    limit: int,
) -> dict:
    end = _after(to_date) if to_date else None
    if from_date:
        _after(from_date)
        if end and from_date >= end:
            raise ApiError("date_invalid", 422)

    def read():
        if book_ids is None:
            books = [book for book, _ in _books(session, principal)]
        else:
            books = [_book(session, principal, identifier) for identifier in set(book_ids)]
        code = currency
        if code is None and (min_amount is not None or max_amount is not None):
            codes = {book.currency for book in books}
            if len(codes) != 1:
                raise ApiError("currency_required", 422)
            code = codes.pop()
        if code is not None and code not in CURRENCY_SCALES:
            raise ApiError("currency_unsupported", 422)
        low, high = (_amount(value, code) for value in (min_amount, max_amount))
        if low and high and low.minor > high.minor:
            raise ApiError("amount_invalid", 422)
        conditions = [
            search.Condition("tag", "", frozenset({str(identifier)}))
            for identifier in tag_ids or []
        ]
        if category_ids:
            conditions.append(search.Condition("category", "", frozenset(map(str, category_ids))))
        if low or high:
            conditions.append(search.Condition("amount", "", min_amount=low, max_amount=high))
        needles = [search.needle(word) for word in search.split_text(text)]

        scope_ids = [book.id for book in books]
        payload = SyncEntity.payload
        query = select(SyncEntity.id, SyncEntity.payload).where(
            SyncEntity.scope_id.in_(scope_ids),
            SyncEntity.entity_type == "bill",
            SyncEntity.deleted.is_(False),
        )
        if from_date:
            query = query.where(payload["business_date"].astext >= from_date)
        if end:
            query = query.where(payload["business_date"].astext < end)
        if types:
            query = query.where(payload["bill_type"].astext.in_(types))
        if code:
            query = query.where(payload["money"]["currency"].astext == code)
        names = _Names(session, principal, scope_ids)
        found, totals, scanned = [], {}, 0
        for identifier, data in session.execute(query.execution_options(yield_per=1000)):
            scanned += 1
            if scanned > MAX_SCANNED_BILLS:
                raise ApiError("search_limit", 413)
            if conditions or needles:
                document = names.document(data)
                if not document.satisfies(conditions) or not document.contains_all(needles):
                    continue
            found.append((data["business_date"], data.get("occurred_at") or "", identifier))
            money = data["money"]
            key = (money["currency"], data["bill_type"])
            count, minor = totals.get(key, (0, 0))
            totals[key] = (count + 1, minor + int(money["amount_minor"]))
        found.sort(key=lambda item: item[2])
        found.sort(key=lambda item: item[:2], reverse=True)
        page = [item[2] for item in found[offset : offset + limit]]
        rows = {
            row.id: row
            for row in session.scalars(select(SyncEntity).where(SyncEntity.id.in_(page)))
        }
        following = offset + limit
        return {
            "total_count": len(found),
            "totals": [
                {
                    "currency": money_code,
                    "type": kind,
                    "count": count,
                    # Python integers do not overflow, so format without Money's range check.
                    "amount": _plain(minor, CURRENCY_SCALES[money_code]),
                }
                for (money_code, kind), (count, minor) in sorted(totals.items())
            ],
            "bills": [names.describe(rows[identifier]) for identifier in page],
            "next_offset": following if following < len(found) else None,
        }

    return _snapshot(session, principal, read)


def _plain(minor: int, scale: int) -> str:
    digits = str(minor).zfill(scale + 1)
    return digits if scale == 0 else f"{digits[:-scale]}.{digits[-scale:]}"


def get_bill(session: Session, principal: Principal, bill_id: UUID) -> dict:
    def read():
        row = visible_entity(session, principal, bill_id, "bill")
        return {"bill": _Names(session, principal, [row.scope_id]).describe(row)}

    return _snapshot(session, principal, read)


def get_report(
    session: Session,
    principal: Principal,
    book_id: UUID,
    from_date: str,
    to_date: str,
    include_days: bool,
    mine_only: bool = False,
) -> dict:
    report = read_book_report(
        session, principal, book_id, from_date, _after(to_date), mine_only=mine_only
    )["report"]
    result = {
        "book_id": str(book_id),
        "from_date": from_date,
        "to_date": to_date,
        "currency": report["report_currency"],
        "available": report["available"],
        "issues": report["issues"],
    }
    if not report["available"]:
        return result
    code = report["report_currency"]
    names = {item["id"]: item for item in list_catalog(session, principal, book_id)["categories"]}

    def by_category(values):
        return [
            {
                "category_id": key,
                "name": names[key]["name"] if key in names else None,
                "parent_id": names[key]["parent_id"] if key in names else None,
                "amount": _decimal(value, code),
            }
            for key, value in sorted(values.items(), key=lambda item: -int(item[1]))
        ]

    budget = report["budget"]
    return {
        **result,
        "totals": _decimals(report["totals"], code),
        "expense_by_category": by_category(report["category_expense_minor"]),
        "income_by_category": by_category(report["category_income_minor"]),
        "budget": budget
        and {
            **_decimals({k: v for k, v in budget.items() if k != "categories"}, code),
            "categories": [
                {"category_id": key, **_decimals(value, code)}
                for key, value in budget["categories"].items()
            ],
        },
        "days": {day: _decimals(value, code) for day, value in report["calendar"].items()}
        if include_days
        else None,
    }


def list_budgets(session: Session, principal: Principal, book_id: UUID) -> dict:
    def read():
        _book(session, principal, book_id)
        rows = _entities(session, [book_id], "budget")
        rows.sort(key=lambda row: row.payload["period_start"], reverse=True)
        return {
            "book_id": str(book_id),
            "budgets": [
                {
                    "id": str(row.id),
                    "revision": str(row.revision),
                    "from_date": row.payload["period_start"],
                    "to_date": (
                        business_date(row.payload["period_end_exclusive"]) - timedelta(days=1)
                    ).isoformat(),
                    "total": _money(row.payload["total"]),
                    "categories": [
                        {"category_id": item["category_id"], "limit": _money(item["limit"])}
                        for item in row.payload["categories"]
                    ],
                    "carry_forward": row.payload["carry_forward"],
                }
                for row in rows[:200]
            ],
        }

    return _snapshot(session, principal, read)


def _credit(value: dict | None) -> dict | None:
    return value and {
        "limit": _money(value.get("limit")),
        **{key: value.get(key) for key in ("statement_day", "due_day", "due_days")},
    }


def list_rates(session: Session, principal: Principal) -> dict:
    def read():
        found = config.rates(session, principal.user_id)["rates"]
        preference = config.preferences(session, principal.user_id)["preferences"]
        return {
            "base_currency": preference["base_currency"],
            "valuation_policy": preference["valuation_policy"],
            "total_count": len(found),
            # The newest matter most; the rest would only fill the answer.
            "rates": [
                {
                    "from_currency": item["from_currency"],
                    "to_currency": item["to_currency"],
                    "date": item["effective_date"],
                    "rate": item["rate"],
                }
                for item in reversed(found[-200:])
            ],
        }

    return _snapshot(session, principal, read)


def list_accounts(session: Session, principal: Principal) -> dict:
    def read():
        result = []
        for row in _accounts(session, principal):
            opening = row.payload["opening"]
            result.append(
                {
                    "id": str(row.id),
                    "revision": str(row.revision),
                    # A private account belongs to the user, not to a book.
                    "book_id": None if row.scope_id == principal.user_id else str(row.scope_id),
                    "name": row.payload["name"],
                    "kind": row.payload["kind"],
                    "balance": _money({**opening, "amount_minor": str(row.balance_minor)}),
                    "opening_balance": _money(opening),
                    "opening_date": row.payload.get("opening_date"),
                    "credit": _credit(row.payload.get("credit")),
                    "include_in_net_assets": row.payload["include_in_net_assets"],
                    "archived": row.payload.get("archived", False),
                    "hidden": row.payload["hidden"],
                    "note": row.payload.get("note", ""),
                }
            )
        return {"accounts": result}

    return _snapshot(session, principal, read)


def get_asset_overview(
    session: Session, principal: Principal, book_id: UUID | None, on_date: str | None
) -> dict:
    day = on_date or now().date().isoformat()
    value = read_overview(
        session,
        principal,
        book_id or principal.user_id,
        day,
        mode="as_of" if on_date else "current",
    )
    code = value["base_currency"]
    return {
        "date": day,
        "currency": code,
        "available": value["available"],
        "issues": value["issues"],
        "totals": _decimals(value["totals"], code),
        "totals_by_currency": {
            key: _decimals(item, key) for key, item in value["totals_by_currency"].items()
        },
        "accounts": [
            {
                "id": row["id"],
                "name": row["payload"]["name"],
                "balance": _money(row["historical_balance"] if on_date else row["balance"]),
                "value_in_currency": _decimal(row["valuation_minor"], code),
                "issues": row["issues"],
            }
            for row in value["accounts"]
        ],
    }


def get_asset_history(
    session: Session, principal: Principal, book_id: UUID | None, from_date: str, to_date: str
) -> dict:
    value = read_history(
        session, principal, book_id or principal.user_id, from_date, _after(to_date)
    )
    code = value["base_currency"]
    return {
        "currency": code,
        "points": [
            {
                "date": point["date"],
                "available": point["available"],
                "issues": point["issues"],
                "totals": _decimals(point["totals"], code),
            }
            for point in value["points"]
        ],
    }
