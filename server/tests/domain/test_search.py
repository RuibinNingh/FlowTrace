"""Runs the search cases shared with the Flutter client."""

import json
from pathlib import Path

import pytest

from flowtrace_server.domain import search
from flowtrace_server.domain.money import Money

CASES = json.loads(
    (Path(__file__).resolve().parents[3] / "contracts/fixtures/search/cases.json").read_text(
        "utf-8"
    )
)
WORDS = CASES["vocabulary"]


def vocabulary(case: dict) -> search.Vocabulary:
    return search.Vocabulary(
        today=case.get("today", "2026-12-23"),
        month_start_day=case.get("month_start_day", 1),
        currency=case.get("currency", "CNY"),
        currency_scale=case.get("currency_scale", 2),
        categories=[(item["id"], item["name"]) for item in WORDS["categories"]],
        tags=[(item["id"], item["name"]) for item in WORDS["tags"]],
    )


def described(condition: search.Condition | None) -> dict | None:
    if condition is None:
        return None
    if condition.kind == "date":
        return {
            "kind": "date",
            "from": condition.from_date,
            "end": condition.end_date_exclusive,
        }
    if condition.kind == "amount":
        low, high = condition.min_amount, condition.max_amount
        return {
            "kind": "amount",
            "currency": (low or high).currency,
            "min": str(low.minor) if low else None,
            "max": str(high.minor) if high else None,
        }
    return {"kind": condition.kind, "ids": sorted(condition.ids)}


def combined(words: list[str]) -> list[search.Condition]:
    result: list[search.Condition] = []
    for word in words:
        condition = search.recognize(word, vocabulary({}))
        assert condition is not None, word
        result = search.add_condition(result, condition)
    return result


def document(bill: dict) -> search.Document:
    categories = {item["id"]: item for item in WORDS["categories"]}
    tags = {item["id"]: item["name"] for item in WORDS["tags"]}
    accounts = {item["id"]: item["name"] for item in WORDS["accounts"]}
    path, cursor = [], bill["category_id"]
    while cursor is not None:
        path.append(cursor)
        cursor = categories[cursor]["parent_id"]
    return search.Document(
        business_date=bill["business_date"],
        bill_type=bill["bill_type"],
        money=Money(bill["currency"], bill["currency_scale"], int(bill["amount_minor"])),
        note=bill["note"],
        category_names=[categories[key]["name"] for key in path],
        tag_names=[tags[key] for key in bill["tag_ids"]],
        account_names=[accounts[key] for key in bill["account_ids"] if key in accounts],
        category_path=path,
        tag_ids=bill["tag_ids"],
    )


@pytest.mark.parametrize("case", CASES["split"], ids=lambda case: repr(case["text"]))
def test_split(case):
    assert search.split_text(case["text"]) == case["words"]


@pytest.mark.parametrize("case", CASES["fold"], ids=lambda case: case["text"])
def test_fold_keeps_length(case):
    assert search.fold_text(case["text"]) == case["folded"]
    assert len(case["text"]) == len(case["folded"])


@pytest.mark.parametrize("case", CASES["recognize"], ids=lambda case: case["word"])
def test_recognize(case):
    assert described(search.recognize(case["word"], vocabulary(case))) == case["expect"]


@pytest.mark.parametrize("case", CASES["combine"], ids=lambda case: " ".join(case["words"]))
def test_combine(case):
    assert [item.word for item in combined(case["words"])] == case["expect"]


@pytest.mark.parametrize(
    "case", CASES["match"], ids=lambda case: " ".join([case["text"], *case["conditions"]])
)
def test_match(case):
    conditions = combined(case["conditions"])
    needles = [search.needle(word) for word in search.split_text(case["text"])]
    assert [
        bill["id"]
        for bill in CASES["bills"]
        if (item := document(bill)).satisfies(conditions) and item.contains_all(needles)
    ] == case["expect"]
