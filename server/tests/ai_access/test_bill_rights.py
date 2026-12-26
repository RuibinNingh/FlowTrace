"""Who may change a bill, cell by cell, through the app's sync and through an AI key."""

import pytest
from ai_helpers import code, make_key
from sqlalchemy.orm import Session
from test_mcp_write import ALL, remove, update

from flowtrace_server.sync.attribution import payer_value
from flowtrace_server.sync.models import SyncEntity
from tests.people.test_favors import person
from tests.people.test_people import clients
from tests.sync.helpers import actor, expense, money, operation, push, share

pytestmark = pytest.mark.postgres
# The four rows of the table, the last one in its three shapes: who may change the
# amount or delete the bill, and who may change the note.
TABLE = {
    "own": ({"me"}, {"me"}),
    "waiting": ({"me", "payer"}, {"me", "payer"}),
    "accepted": ({"payer"}, {"me", "payer"}),
    "person": ({"me"}, {"me"}),
    "unknown": ({"me"}, {"me"}),
    "unsaid": ({"me"}, {"me"}),
}


def written(engine, book, who, row, mother):
    payer = {
        "own": {"kind": "member", "user_id": str(who["me"].principal.user_id)},
        "waiting": {"kind": "member", "user_id": str(who["payer"].principal.user_id)},
        "person": {"kind": "person", "person_id": mother},
        "unknown": {"kind": "unknown"},
        "unsaid": None,
    }[{"accepted": "waiting"}.get(row, row)]
    payload = expense(book, note="原来") | ({"payer": payer} if payer else {})
    command = operation(book, "bill", payload)
    assert push(engine, who["me"], command)[0]["status"] == "applied"
    if row == "accepted":
        # Saving it unchanged is the payer's nod.
        nod = operation(
            book,
            "bill",
            payload,
            identifier=command["entity_id"],
            action="update",
            revision="1",
        )
        assert push(engine, who["payer"], nod)[0]["status"] == "applied"
    return command["entity_id"], payload


def through_sync(engine, who, book, identifier, payload, act):
    with Session(engine) as session:
        revision = str(session.get(SyncEntity, identifier).revision)
    change = {"money": {"money": money("999")}, "note": {"note": "改过"}, "delete": None}[act]
    # A client leaves the payer out when it did not touch it.
    plain = {key: value for key, value in payload.items() if key != "payer"}
    row = operation(
        book,
        "bill",
        {} if change is None else plain | change,
        identifier=identifier,
        action="delete" if change is None else "update",
        revision=revision,
    )
    result = push(engine, who, row)[0]
    return None if result["status"] == "applied" else result["error"]["code"]


def through_ai(client, engine, key, identifier, act):
    with Session(engine) as session:
        revision = session.get(SyncEntity, identifier).revision
    if act == "delete":
        value = remove(client, key, ("bill", identifier, revision))
    else:
        change = {"amount": "9.99"} if act == "money" else {"note": "改过"}
        value = update(client, key, identifier, revision, **change)
    if "results" not in value:
        return code(value)
    row = value["results"][0]
    return row["error"]["code"] if row.get("error") else None


@pytest.mark.parametrize("way", ["sync", "ai"])
@pytest.mark.parametrize("row", TABLE)
def test_every_cell_of_the_table(client, postgres_engine, tmp_path, row, way):
    who = {name: actor(postgres_engine) for name in ("me", "payer", "other")}
    book = who["me"].book_id
    share(postgres_engine, who["me"], who["payer"])
    share(postgres_engine, who["me"], who["other"])
    web, _ = clients(postgres_engine, tmp_path)
    with web:
        mother = person(web, who["me"])
    keys = {name: make_key(postgres_engine, one, ALL)[0] for name, one in who.items()}
    for name in who:
        for act in ("money", "note", "delete"):
            identifier, payload = written(postgres_engine, book, who, row, mother)
            with Session(postgres_engine) as session:
                before = session.get(SyncEntity, identifier)
                facts = (payer_value(before), before.recorded_by_user_id, before.payload)
            if way == "sync":
                refused = through_sync(postgres_engine, who[name], book, identifier, payload, act)
            else:
                refused = through_ai(client, postgres_engine, keys[name], identifier, act)
            money_rights, note_rights = TABLE[row]
            allowed = name in (note_rights if act == "note" else money_rights)
            assert (refused is None) == allowed, (row, name, act, refused)
            with Session(postgres_engine) as session:
                after = session.get(SyncEntity, identifier)
                # Whoever edits, the payer and the recorder stay who they were.
                assert (payer_value(after), after.recorded_by_user_id) == facts[:2]
                if not allowed:
                    assert after.payload == facts[2] and not after.deleted
