"""Turn tool arguments into complete ledger payloads. Nothing here writes.

The ledger commands remain the authority on accounting rules. This module only
fills in what a person would see on the form: derived amounts, defaults, and
unchanged fields. It also refuses references the key itself may not see, because
the writing step runs with access to every account the user owns.
"""

from copy import deepcopy
from datetime import timezone
from uuid import UUID

from pydantic import ValidationError
from sqlalchemy import select
from sqlalchemy.orm import Session

from flowtrace_server.auth.dependencies import Principal
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.books.models import Book, SyncScope
from flowtrace_server.domain.money import DomainError, Money, convert_money, parse_display
from flowtrace_server.domain.timezone_rules import local_wall_time, resolve_local_time
from flowtrace_server.sync.commands import TWO_ACCOUNT_KINDS
from flowtrace_server.sync.common import CURRENCY_SCALES, visible_entity, visible_scopes
from flowtrace_server.sync.models import SyncEntity
from flowtrace_server.sync.projections import account_links, public_bill
from flowtrace_server.sync.schemas import PAYLOAD_TYPES, management_payload

RECEIPT_KINDS = {"refund", "reimbursement"}
ACCOUNT_FIELDS = {"account_id", "from_account_id", "to_account_id", "fee"}
AMOUNT_FIELDS = {"amount", "currency", "exchange_rate"}
# What may change on a bill whose money belongs to another member.
SHARED_FIELDS = {
    "note",
    "category_id",
    "tag_ids",
    "reimbursable",
    "exclude_from_statistics",
    "exclude_from_budget",
}
# Fields that null empties; for the others null means unchanged.
CLEARABLE = ACCOUNT_FIELDS | {
    "note",
    "category_id",
    "tag_ids",
    "time",
    "original_amount",
    "source_bills",
}
DEFAULT_COLOR = "#2279D7"


class DraftError(ApiError):
    """A rejected item. ``detail`` may hold only what this key can already read."""

    def __init__(self, code: str, status: int = 422, **detail):
        super().__init__(code, status)
        self.detail = detail


def checked(entity_type: str, payload: dict) -> dict:
    """Apply the wire model's own rules and surface their stable code."""
    try:
        PAYLOAD_TYPES[entity_type].model_validate(payload)
    except ValidationError as error:
        cause = (error.errors()[0].get("ctx") or {}).get("error")
        code = getattr(cause, "code", None) or (str(cause) if cause else "arguments_invalid")
        raise DraftError(code) from None
    return payload


def _parse(text: str, currency: str, *, positive: bool = True) -> Money:
    if currency not in CURRENCY_SCALES:
        raise DraftError("currency_unsupported")
    try:
        value = parse_display(text, currency, CURRENCY_SCALES[currency])
    except DomainError:
        raise DraftError("amount_invalid") from None
    if positive and value.minor <= 0:
        raise DraftError("amount_invalid")
    return value


def _convert(money: Money, rate: str, currency: str) -> Money:
    try:
        return convert_money(money, rate, currency, CURRENCY_SCALES[currency])
    except DomainError as error:
        raise DraftError(error.code) from None


def _reporting(money: Money, rate: str | None, day: str, book: Book, source: str) -> dict | None:
    if money.currency == book.currency:
        if rate is not None:
            raise DraftError("exchange_rate_not_needed")
        return None
    if rate is None:
        raise DraftError("fx.rate_required")
    converted = _convert(money, rate, book.currency)
    return {
        "rate": rate,
        "rate_date": day,
        "rate_source": source,
        "report_currency": converted.currency,
        "report_scale": converted.currency_scale,
        "report_amount_minor": str(converted.minor),
    }


class BillDrafter:
    """Builds payloads for one book, sharing its lookups between items."""

    def __init__(self, session: Session, principal: Principal):
        self.session, self.principal = session, principal
        grant = principal.grant
        self.sees_accounts = grant is None or "assets.read" in grant.permissions
        self.scopes = {scope.id for scope in visible_scopes(session, principal)}

    def _account(self, identifier: UUID | str) -> SyncEntity:
        try:
            return visible_entity(self.session, self.principal, UUID(str(identifier)), "account")
        except ApiError:
            raise DraftError("account_unavailable") from None

    def shares_money(self, payload: dict) -> bool:
        """Whether the bill involves accounts or bills this user or key cannot reach."""
        for identifier in account_links(payload).values():
            account = self.session.get(SyncEntity, identifier)
            scope = account and self.session.get(SyncScope, account.scope_id)
            if scope is None or (
                scope.kind == "user" and scope.owner_user_id != self.principal.user_id
            ):
                return True
        for item in payload.get("allocations", []):
            source = self.session.get(SyncEntity, UUID(item["source_bill_id"]))
            if source is None or source.scope_id not in self.scopes:
                return True
        return False

    def create(self, book: Book, given: dict) -> dict:
        payload = {
            "bill_type": given["type"],
            "book_id": str(book.id),
            "business_timezone": book.timezone,
            "tag_ids": [],
            "attachment_ids": [],
            "source": "manual",
            "flags": {"exclude_from_statistics": False, "exclude_from_budget": False},
            "note": "",
            "allocations": [],
            "income_component_minor": "0",
        }
        given = {k: v for k, v in given.items() if k != "type" and v is not None}
        return self._apply(book, payload, given, new=True)

    def update(self, book: Book, row: SyncEntity, given: dict) -> dict:
        given = {k: v for k, v in given.items() if v is not None or k in CLEARABLE}
        if self.shares_money(row.payload):
            if not set(given) <= SHARED_FIELDS:
                raise DraftError("shared_money")
            payload = public_bill(self.session, row)["payload"]
            self._simple(payload, given)
            return checked("bill", {**payload, "preserve_hidden_financial_links": True})
        if row.payload["bill_type"] == "balance_adjustment" and not set(given) <= (
            SHARED_FIELDS | {"date", "time"}
        ):
            raise DraftError("adjustment_fixed")
        return self._apply(book, deepcopy(row.payload), given, new=False)

    @staticmethod
    def _simple(payload: dict, given: dict) -> None:
        if "note" in given:
            payload["note"] = given["note"] or ""
        if "category_id" in given:
            payload["category_id"] = given["category_id"] and str(given["category_id"])
        if "tag_ids" in given:
            payload["tag_ids"] = [str(value) for value in given["tag_ids"] or []]
        if given.get("reimbursable") is not None:
            if payload["bill_type"] != "expense":
                raise DraftError("reimbursement_tracking_expense_only")
            payload["reimbursement_tracking"] = given["reimbursable"]
        for flag in ("exclude_from_statistics", "exclude_from_budget"):
            if given.get(flag) is not None:
                payload["flags"][flag] = given[flag]

    def _apply(self, book: Book, payload: dict, given: dict, *, new: bool) -> dict:
        if not self.sees_accounts and ACCOUNT_FIELDS & set(given):
            raise DraftError("assets_permission_required")
        kind = payload["bill_type"]
        double = kind in TWO_ACCOUNT_KINDS
        self._simple(payload, given)
        if given.get("paid_by") is not None:
            payload["payer"] = given["paid_by"]
        self._when(payload, given)

        allowed = {"from_account_id", "to_account_id", "fee"} if double else {"account_id"}
        if (ACCOUNT_FIELDS - allowed) & set(given) or ("received_amount" in given and not double):
            raise DraftError("fields_not_for_type")
        accounts = {}
        for field in allowed - {"fee"}:
            if field in given:
                payload[field] = given[field] and str(given[field])
                if given[field]:
                    accounts[field] = self._account(given[field]).payload["opening"]["currency"]

        money, previous = self._money(book, payload, given, accounts, new=new)
        if double:
            self._target(payload, given, accounts, money, previous)
            if "fee" in given:
                payload["fee"] = given["fee"] and self._fee(book, payload, given["fee"])
        changed = previous is None or money != previous
        self._discount(payload, given, money, changed)
        self._sources(payload, given, money, changed)
        return checked("bill", payload)

    @staticmethod
    def _when(payload: dict, given: dict) -> None:
        zone, old = payload["business_timezone"], payload.get("occurred_at")
        if given.get("date"):
            payload["business_date"] = given["date"]
        if "time" in given:
            clock = given["time"] and given["time"] + ":00"
        elif old and "date" in given:
            clock = local_wall_time(old, zone)  # The same clock time on the new day.
        else:
            return
        try:
            payload["occurred_at"] = clock and (
                resolve_local_time(f"{payload['business_date']}T{clock}", zone)
                .astimezone(timezone.utc)
                .strftime("%Y-%m-%dT%H:%M:%SZ")
            )
        except DomainError:
            raise DraftError("date_invalid") from None

    @staticmethod
    def _money(book, payload, given, accounts, *, new) -> tuple[Money, Money | None]:
        previous = None if new else Money.from_json(payload["money"])
        if not new and not AMOUNT_FIELDS & set(given):
            return previous, previous
        if "currency" in given and "amount" not in given:
            raise DraftError("amount_required")
        currency = given.get("currency") or (
            previous.currency
            if previous
            # Money leaving an account is naturally stated in that account's currency.
            else accounts.get("from_account_id", book.currency)
        )
        money = _parse(given["amount"], currency) if given.get("amount") else previous
        payload["money"] = money.to_json()
        old = payload.get("reporting") if previous and previous.currency == currency else None
        rate = given.get("exchange_rate")
        if rate is None and old is not None and currency != book.currency:
            payload["reporting"] = _reporting(
                money, old["rate"], old["rate_date"], book, old["rate_source"]
            )
        else:
            payload["reporting"] = _reporting(money, rate, payload["business_date"], book, "manual")
        return money, previous

    def _target(self, payload, given, accounts, money, previous) -> None:
        fields = AMOUNT_FIELDS | {"received_amount", "from_account_id", "to_account_id"}
        if previous is not None and not fields & set(given):
            return
        old = payload.get("target_money")
        currency = accounts.get("to_account_id") or (old["currency"] if old else None)
        if currency is None:
            currency = previous.currency if previous else money.currency
        received = given.get("received_amount")
        frozen = payload.get("transfer_fx")
        if currency == money.currency:
            if frozen:
                raise DraftError("fx.frozen_rate_required")
            if received is not None and _parse(received, currency) != money:
                raise DraftError("received_amount_mismatch")
            payload["target_money"] = None
        elif frozen:
            if received is not None:
                raise DraftError("fx.frozen_rate_required")
            payload["target_money"] = _convert(money, frozen["rate"], currency).to_json()
        elif received is not None:
            payload["target_money"] = _parse(received, currency).to_json()
        elif previous is None or money != previous or not old or old["currency"] != currency:
            raise DraftError("received_amount_required")

    def _fee(self, book: Book, payload: dict, given: dict) -> dict:
        identifier = given.get("account_id") or payload.get("from_account_id")
        if identifier is None:
            raise DraftError("fee_account_required")
        money = _parse(given["amount"], self._account(identifier).payload["opening"]["currency"])
        category = given.get("category_id")
        return {
            "money": money.to_json(),
            "account_id": str(identifier),
            "category_id": category and str(category),
            "flags": {"exclude_from_statistics": False, "exclude_from_budget": False},
            "reporting": _reporting(
                money, given.get("exchange_rate"), payload["business_date"], book, "manual"
            ),
        }

    @staticmethod
    def _discount(payload: dict, given: dict, money: Money, changed: bool) -> None:
        if "original_amount" not in given:
            if changed and payload.get("gross_amount_minor") is not None:
                raise DraftError("original_amount_required")
            return
        if given["original_amount"] is None:
            payload["gross_amount_minor"] = payload["discount_minor"] = None
            return
        if payload["bill_type"] != "expense":
            raise DraftError("fields_not_for_type")
        gross = _parse(given["original_amount"], money.currency)
        if gross.minor < money.minor:
            raise DraftError("discount_amount_mismatch")
        payload["gross_amount_minor"] = str(gross.minor)
        payload["discount_minor"] = str(gross.minor - money.minor)

    def _sources(self, payload: dict, given: dict, money: Money, changed: bool) -> None:
        kind = payload["bill_type"]
        if kind not in RECEIPT_KINDS:
            if given.get("source_bills"):
                raise DraftError("fields_not_for_type")
            return
        if "source_bills" in given:
            payload["allocations"] = [
                self._source(item, money) for item in given["source_bills"] or []
            ]
        elif changed and payload["allocations"]:
            raise DraftError("source_bills_required")
        elif not changed:
            return
        income = money.minor - sum(
            int(item["receipt_amount_minor"]) for item in payload["allocations"]
        )
        if income < 0 or (income and kind == "reimbursement"):
            raise DraftError("allocation_amount_mismatch")
        payload["income_component_minor"] = str(income)

    def _source(self, given: dict, money: Money) -> dict:
        try:
            source = visible_entity(self.session, self.principal, given["bill_id"], "bill")
        except ApiError:
            raise DraftError("source_bill_unavailable") from None
        amount = _parse(given["amount"], source.payload["money"]["currency"])
        rate = given.get("exchange_rate")
        if amount.currency == money.currency:
            if rate is not None:
                raise DraftError("exchange_rate_not_needed")
            received = amount
        elif rate is None:
            raise DraftError("fx.rate_required")
        else:
            received = _convert(amount, rate, money.currency)
        return {
            "source_bill_id": str(source.id),
            "source_amount_minor": str(amount.minor),
            "receipt_amount_minor": str(received.minor),
            "rate": rate,
        }


def _siblings(session: Session, book: Book, entity_type: str, link: str, parent, kind: str):
    return [
        row
        for row in session.scalars(
            select(SyncEntity).where(
                SyncEntity.scope_id == book.id,
                SyncEntity.entity_type == entity_type,
                SyncEntity.deleted.is_(False),
            )
        )
        if row.payload.get(link) == parent
        and row.payload.get("kind", "tag" if entity_type == "tag" else None) == kind
    ]


def _place(session, book, row, payload, entity_type, link) -> dict:
    """Refuse a second item with the same name in one list, and append new ones."""
    siblings = _siblings(session, book, entity_type, link, payload[link], payload["kind"])
    payload["name"] = payload["name"].strip()
    for other in siblings:
        if (row is None or other.id != row.id) and other.payload["name"] == payload["name"]:
            raise DraftError("name_exists", 409, existing_id=str(other.id))
    if row is None:
        orders = [other.payload.get("sort_order", 0) for other in siblings]
        payload["sort_order"] = min(max(orders, default=-1) + 1, 2**31 - 1)
    return checked(entity_type, payload)


def _changes(given: dict, *names: str) -> dict:
    return {key: given[key] for key in names if given.get(key) is not None}


def category_payload(session: Session, book: Book, row: SyncEntity | None, given: dict) -> dict:
    if row is None:
        if not given.get("name") or not given.get("kind"):
            raise DraftError("name_and_kind_required")
        payload = {
            "parent_id": None,
            "icon": "salary" if given["kind"] == "income" else "other",
            "archived": False,
        }
    else:
        payload = management_payload("category", row.payload)
    payload |= _changes(given, "name", "kind", "archived")
    if "parent_id" in given:
        payload["parent_id"] = given["parent_id"] and str(given["parent_id"])
    if given.get("emoji"):
        payload["glyph"] = given["emoji"]
    return _place(session, book, row, payload, "category", "parent_id")


def tag_payload(session: Session, book: Book, row: SyncEntity | None, given: dict) -> dict:
    if row is None:
        if not given.get("name"):
            raise DraftError("name_required")
        payload = {
            "kind": "group" if given.get("is_group") else "tag",
            "group_id": None,
            "color": DEFAULT_COLOR,
            "archived": False,
        }
    else:
        payload = management_payload("tag", row.payload)
        if given.get("is_group") not in {None, payload["kind"] == "group"}:
            raise DraftError("tag.definition_in_use")
    payload |= _changes(given, "name", "color", "archived")
    if "group_id" in given:
        payload["group_id"] = given["group_id"] and str(given["group_id"])
    return _place(session, book, row, payload, "tag", "group_id")


def budget_payload(book: Book, row: SyncEntity | None, given: dict, after) -> dict:
    if row is None:
        if not given.get("from_date") or not given.get("to_date"):
            raise DraftError("date_required")
        payload = {"total": None, "categories": [], "carry_forward": False}
    else:
        payload = deepcopy(row.payload)
    if given.get("from_date"):
        payload["period_start"] = given["from_date"]
    if given.get("to_date"):
        payload["period_end_exclusive"] = after(given["to_date"])
    if "total" in given:
        payload["total"] = (
            None
            if given["total"] is None
            else _parse(given["total"], book.currency, positive=False).to_json()
        )
    if "categories" in given:
        payload["categories"] = [
            {
                "category_id": str(item["category_id"]),
                "limit": _parse(item["limit"], book.currency, positive=False).to_json(),
            }
            for item in given["categories"] or []
        ]
    payload |= _changes(given, "carry_forward")
    return checked("budget", payload)


def adjustment_payload(book: Book, account: SyncEntity, given: dict) -> dict:
    """A bill that brings the account from its present balance to the stated one."""
    opening = account.payload["opening"]
    target = _parse(given["balance"], opening["currency"], positive=False)
    delta = target.minor - account.balance_minor
    if delta == 0:
        raise DraftError("balance_unchanged")
    money = Money(target.currency, target.currency_scale, abs(delta))
    return checked(
        "bill",
        {
            "bill_type": "balance_adjustment",
            "book_id": str(book.id),
            "money": money.to_json(),
            "account_id": str(account.id),
            "target_balance_minor": str(target.minor),
            "business_date": given["date"],
            "business_timezone": book.timezone,
            "note": given.get("note") or "",
            "reporting": _reporting(
                money, given.get("exchange_rate"), given["date"], book, "manual"
            ),
        },
    )


def account_payload(session: Session, scope_id: UUID, row: SyncEntity | None, given: dict) -> dict:
    if row is None:
        if not given.get("name") or not given.get("kind"):
            raise DraftError("name_and_account_kind_required")
        orders = [
            item.payload.get("sort_order", 0)
            for item in session.scalars(
                select(SyncEntity).where(
                    SyncEntity.scope_id == scope_id,
                    SyncEntity.entity_type == "account",
                    SyncEntity.deleted.is_(False),
                )
            )
        ]
        currency, balance = given.get("currency") or "CNY", given.get("opening_balance") or "0"
        payload = {
            "include_in_net_assets": True,
            "hidden": False,
            "sort_order": min(max(orders, default=-1) + 1, 2**31 - 1),
            "opening": _parse(balance, currency, positive=False).to_json(),
        }
    else:
        payload = management_payload("account", row.payload)
        old = Money.from_json(payload["opening"])
        currency = given.get("currency") or old.currency
        balance = given.get("opening_balance")
        if currency != old.currency and balance is None:
            raise DraftError("amount_required")
        if balance is not None:
            payload["opening"] = _parse(balance, currency, positive=False).to_json()
    payload |= _changes(
        given, "name", "kind", "opening_date", "include_in_net_assets", "hidden", "archived"
    )
    payload["name"] = payload["name"].strip()
    if "note" in given:
        payload["note"] = given["note"] or ""
    if "card_last_four" in given:
        payload["card_last_four"] = given["card_last_four"]
    if "credit" in given:
        credit, old = given["credit"], payload.get("credit") or {}
        payload["credit"] = credit and {
            "limit": _parse(credit["limit"], currency, positive=False).to_json()
            if credit.get("limit")
            else None,
            "statement_day": credit.get("statement_day"),
            "statement_day_inclusive": old.get("statement_day_inclusive", True),
            "due_mode": "fixed_day"
            if credit.get("due_day")
            else "days_after"
            if credit.get("due_days")
            else None,
            "due_day": credit.get("due_day"),
            "due_days": credit.get("due_days"),
        }
    return checked("account", payload)


def book_payload(row: SyncEntity | None, given: dict) -> dict:
    payload = (
        {"currency": "CNY", "timezone": "Asia/Shanghai", "month_start_day": 1}
        if row is None
        else management_payload("book", row.payload)
    )
    payload |= _changes(given, "name", "currency", "timezone", "month_start_day")
    payload["name"] = payload["name"].strip()
    if payload["currency"] not in CURRENCY_SCALES:
        raise DraftError("currency_unsupported")
    return checked("book", payload)


class Catalog:
    """The categories and tags of one book that new bills may use, by name."""

    def __init__(self, session: Session, book: Book):
        self.categories, self.tags = {}, {}
        rows = {
            str(row.id): row.payload
            for row in session.scalars(
                select(SyncEntity).where(
                    SyncEntity.scope_id == book.id,
                    SyncEntity.entity_type.in_(["category", "tag"]),
                    SyncEntity.deleted.is_(False),
                )
            )
        }
        for identifier, payload in rows.items():
            above = rows.get(payload.get("parent_id") or payload.get("group_id")) or {}
            if payload.get("archived") or above.get("archived"):
                continue
            if "parent_id" in payload:
                key = (payload["kind"], above.get("name"), payload["name"])
                self.categories.setdefault(key, identifier)
            elif payload.get("kind", "tag") == "tag":
                self.tags.setdefault(payload["name"], identifier)

    def category_named(self, kind: str, text: str) -> str:
        """``上级/下级``, or one name when only one category has it."""
        parts = [part.strip() for part in text.split("/")]
        found = [
            (parent, name, identifier)
            for (its_kind, parent, name), identifier in self.categories.items()
            if its_kind == kind and [parent, name][-len(parts) :] == parts
        ]
        if not found:  # The name itself may contain a slash.
            found = [
                (parent, name, identifier)
                for (its_kind, parent, name), identifier in self.categories.items()
                if its_kind == kind and name == text.strip()
            ]
        if not found:
            raise DraftError("category_missing", names=[text])
        if len(found) > 1:
            names = ["/".join(filter(None, item[:2])) for item in found]
            raise DraftError("category_ambiguous", names=names)
        return found[0][2]

    def tags_named(self, names: list[str], code: str = "tag_missing") -> list[str]:
        if missing := [name for name in names if name.strip() not in self.tags]:
            raise DraftError(code, names=missing)
        return list(dict.fromkeys(self.tags[name.strip()] for name in names))


class MoveDrafter:
    """Finds the same categories and tags, by name, in the book bills move to."""

    def __init__(self, session: Session, target: Book):
        self.session, self.target = session, target
        self.catalog = Catalog(session, target)

    def _payload(self, identifier: str) -> dict:
        return self.session.get(SyncEntity, UUID(identifier)).payload

    def _category(self, identifier: str | None) -> str | None:
        if identifier is None:
            return None
        payload = self._payload(identifier)
        parent = payload["parent_id"] and self._payload(payload["parent_id"])["name"]
        found = self.catalog.categories.get((payload["kind"], parent, payload["name"]))
        if found is None:
            raise DraftError("move_category_missing", names=[payload["name"]])
        return found

    def draft(self, row: SyncEntity, given: dict) -> dict:
        payload = deepcopy(row.payload)
        if payload.get("attachment_ids"):
            raise DraftError("move_has_images")
        if payload["bill_type"] in RECEIPT_KINDS or payload.get("allocations"):
            raise DraftError("move_has_allocations", 409)
        payload["book_id"] = str(self.target.id)
        payload["category_id"] = (
            given["category_id"] and str(given["category_id"])
            if "category_id" in given
            else self._category(payload.get("category_id"))
        )
        if "tag_ids" in given:
            payload["tag_ids"] = [str(value) for value in given["tag_ids"] or []]
        else:
            names = [self._payload(value)["name"] for value in payload.get("tag_ids", [])]
            payload["tag_ids"] = self.catalog.tags_named(names, "move_tag_missing")
        if payload.get("fee"):
            payload["fee"]["category_id"] = (
                given["fee_category_id"] and str(given["fee_category_id"])
                if "fee_category_id" in given
                else self._category(payload["fee"].get("category_id"))
            )
        return checked("bill", payload)
