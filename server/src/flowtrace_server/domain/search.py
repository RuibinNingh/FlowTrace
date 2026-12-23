"""Shared search rules, defined by contracts/search-v1.md.

The client keeps an equivalent implementation in bill_search.dart; both run
contracts/fixtures/search/cases.json. This module reads no data and no clock.
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from datetime import date, timedelta
from typing import Iterable, Sequence

from .calendar_rules import business_date, period_bounds
from .money import DomainError, Money, parse_display

BILL_TYPE_NAMES = {
    "income": "收入",
    "expense": "支出",
    "transfer": "转账",
    "credit_repayment": "信用卡还款",
    "loan_borrow": "借入",
    "loan_lend": "借出",
    "loan_collect": "收回",
    "loan_repay": "还款",
    "refund": "退款",
    "reimbursement": "报销",
    "balance_adjustment": "余额调整",
}
_TYPE_WORDS = {
    "支出": "expense",
    "收入": "income",
    "转账": "transfer",
    "退款": "refund",
    "报销": "reimbursement",
}
_SPACE = re.compile("[ \t\r\n\u00a0\u3000]+")


def split_text(text: str) -> list[str]:
    return [word for word in _SPACE.split(text) if word]


def _fold(char: str) -> str:
    code = ord(char)
    if 0xFF01 <= code <= 0xFF5E:
        code -= 0xFEE0
    if 0x41 <= code <= 0x5A:
        code += 0x20
    elif 0x80 <= code < 0x2E80 and code != 0x130:
        lower = chr(code).lower()
        if len(lower) == 1:
            return lower
    return chr(code)


def fold_text(text: str) -> str:
    return "".join(map(_fold, text))


def needle(word: str) -> str:
    """A leading ``#`` hints at a tag and need not be present in the text."""
    folded = fold_text(word)
    return folded[1:] if len(folded) > 1 and folded.startswith("#") else folded


@dataclass(frozen=True)
class Vocabulary:
    """``categories`` and ``tags`` are (id, name) pairs the caller may see.

    ``month_start_day`` applies only when a single book is searched.
    """

    today: str
    month_start_day: int = 1
    currency: str | None = None
    currency_scale: int | None = None
    categories: Sequence[tuple[str, str]] = ()
    tags: Sequence[tuple[str, str]] = ()


@dataclass(frozen=True)
class Condition:
    kind: str  # date, amount, tag, category or type
    word: str
    ids: frozenset[str] = frozenset()
    from_date: str | None = None
    end_date_exclusive: str | None = None
    min_amount: Money | None = None
    max_amount: Money | None = None


def recognize(word: str, vocabulary: Vocabulary) -> Condition | None:
    folded = fold_text(word)
    if dates := _dates(folded, vocabulary):
        return Condition("date", word, from_date=dates[0], end_date_exclusive=dates[1])
    if amounts := _amounts(folded, vocabulary):
        return Condition("amount", word, min_amount=amounts[0], max_amount=amounts[1])
    if folded.startswith("#"):
        ids = _named(vocabulary.tags, folded[1:])
        return Condition("tag", word, ids) if ids else None
    if ids := _named(vocabulary.categories, folded):
        return Condition("category", word, ids)
    kind = _TYPE_WORDS.get(folded)
    return Condition("type", word, frozenset({kind})) if kind else None


def add_condition(current: Sequence[Condition], added: Condition) -> list[Condition]:
    """A later date, amount or type replaces the earlier one."""
    accumulates = added.kind in {"tag", "category"}
    kept = [
        value
        for value in current
        if value.kind != added.kind or (accumulates and value.ids != added.ids)
    ]
    return [*kept, added]


def _named(values: Iterable[tuple[str, str]], name: str) -> frozenset[str]:
    return frozenset(key for key, value in values if fold_text(value.strip()) == name)


_DATE = re.compile(r"(?:([0-9]{4})年)?(?:([0-9]{1,2})月份?)?(?:([0-9]{1,2})[日号])?")


def _span(start: date, days: int) -> tuple[str, str]:
    return start.isoformat(), (start + timedelta(days=days)).isoformat()


def _year(value: int) -> tuple[str, str]:
    return date(value, 1, 1).isoformat(), date(value + 1, 1, 1).isoformat()


def _dates(word: str, vocabulary: Vocabulary) -> tuple[str, str] | None:
    today, start_day = business_date(vocabulary.today), vocabulary.month_start_day

    def month(year: int, number: int) -> tuple[str, str]:
        # The month named N starts on that month's start day.
        following = date(year + number // 12, number % 12 + 1, 1)
        last = (following - timedelta(days=1)).day
        return period_bounds(date(year, number, min(start_day, last)).isoformat(), start_day)

    monday = today - timedelta(days=today.weekday())
    match word:
        case "今天":
            return _span(today, 1)
        case "昨天":
            return _span(today - timedelta(days=1), 1)
        case "前天":
            return _span(today - timedelta(days=2), 1)
        case "本周" | "这周":
            return _span(monday, 7)
        case "上周":
            return _span(monday - timedelta(days=7), 7)
        case "本月" | "这个月":
            return period_bounds(vocabulary.today, start_day)
        case "上月" | "上个月":
            start = business_date(period_bounds(vocabulary.today, start_day)[0])
            return period_bounds((start - timedelta(days=1)).isoformat(), start_day)
        case "今年":
            return _year(today.year)
        case "去年":
            return _year(today.year - 1)

    found = _DATE.fullmatch(word)
    if found is None:
        return None
    y, m, d = (None if part is None else int(part) for part in found.groups())
    if y is not None and not 1900 <= y <= 2100:
        return None
    if m is None:
        return None if y is None or d is not None else _year(y)
    if not 1 <= m <= 12:
        return None
    if d is None:
        if y is not None:
            return month(y, m)
        latest = month(today.year, m)
        return month(today.year - 1, m) if latest[0] > vocabulary.today else latest
    # Without a year, 29 February may lie up to eight years back.
    for back in range(9 if y is None else 1):
        try:
            value = date((y or today.year) - back, m, d)
        except ValueError:
            continue
        if y is not None or value <= today:
            return _span(value, 1)
    return None


_NUMBER = r"((?:0|[1-9][0-9]*)(?:\.[0-9]+)?)[元块]?"
_ABOVE = re.compile(f"(大于|超过|>=?){_NUMBER}")
_BELOW = re.compile(f"(小于|低于|<=?){_NUMBER}")
_AT_LEAST = re.compile(f"{_NUMBER}以上")
_AT_MOST = re.compile(f"{_NUMBER}(?:以下|以内)")
_BETWEEN = re.compile(f"{_NUMBER}[-~到至]{_NUMBER}")


def _amounts(word: str, vocabulary: Vocabulary) -> tuple[Money | None, Money | None] | None:
    currency, scale = vocabulary.currency, vocabulary.currency_scale
    if currency is None or scale is None:
        return None

    def value(text: str, offset: int = 0) -> Money:
        return Money(currency, scale, parse_display(text, currency, scale).minor + offset)

    try:
        if found := _ABOVE.fullmatch(word):
            return value(found[2], 0 if found[1] == ">=" else 1), None
        if found := _BELOW.fullmatch(word):
            maximum = value(found[2], 0 if found[1] == "<=" else -1)
            return None if maximum.minor < 0 else (None, maximum)
        if found := _AT_LEAST.fullmatch(word):
            return value(found[1]), None
        if found := _AT_MOST.fullmatch(word):
            return None, value(found[1])
        if found := _BETWEEN.fullmatch(word):
            minimum, maximum = value(found[1]), value(found[2])
            return None if minimum.minor > maximum.minor else (minimum, maximum)
    except DomainError:
        return None  # More precision than the currency has, or out of range.
    return None


class Document:
    """The searchable part of one bill.

    Callers include only what the current user may see; an account they cannot
    see is simply absent. ``category_path`` is the category and its ancestors.
    """

    __slots__ = ("business_date", "bill_type", "money", "category_path", "tag_ids", "_text")

    def __init__(
        self,
        *,
        business_date: str,
        bill_type: str,
        money: Money,
        note: str,
        category_names: Iterable[str],
        tag_names: Iterable[str],
        account_names: Iterable[str],
        category_path: Iterable[str],
        tag_ids: Iterable[str],
    ) -> None:
        self.business_date = business_date
        self.bill_type = bill_type
        self.money = money
        self.category_path = frozenset(category_path)
        self.tag_ids = frozenset(tag_ids)
        # Words never contain a line break, so one cannot match across two fields.
        self._text = fold_text(
            "\n".join(
                [
                    note,
                    *category_names,
                    *tag_names,
                    *account_names,
                    money.display(),
                    money.currency,
                    BILL_TYPE_NAMES.get(bill_type, ""),
                ]
            )
        )

    def contains_all(self, needles: Iterable[str]) -> bool:
        """``needles`` come from :func:`needle`; every one must be present."""
        return all(value in self._text for value in needles)

    def satisfies(self, conditions: Iterable[Condition]) -> bool:
        category: bool | None = None
        for condition in conditions:
            if condition.kind == "date":
                if not condition.from_date <= self.business_date < condition.end_date_exclusive:
                    return False
            elif condition.kind == "amount":
                low, high = condition.min_amount, condition.max_amount
                if (
                    self.money.currency != (low or high).currency
                    or (low and self.money.minor < low.minor)
                    or (high and self.money.minor > high.minor)
                ):
                    return False
            elif condition.kind == "type":
                if self.bill_type not in condition.ids:
                    return False
            elif condition.kind == "tag":
                if not condition.ids & self.tag_ids:
                    return False
            else:
                category = bool(category) or bool(condition.ids & self.category_path)
        return category is not False
