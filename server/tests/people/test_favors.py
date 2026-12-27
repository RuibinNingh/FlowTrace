from datetime import timedelta
from uuid import uuid4

from sqlalchemy import select, text
from sqlalchemy.orm import Session

from flowtrace_server.auth.service import now
from flowtrace_server.people.models import Favor, PersonLink
from tests.people.test_people import clients, headers, invite
from tests.sync.helpers import actor, expense, operation, push, revoke


def person(client, user, name="妈妈"):
    identifier = str(uuid4())
    made = client.post(
        "/api/v1/persons",
        headers=headers(user),
        json={"operation_id": str(uuid4()), "id": identifier, "name": name},
    )
    assert made.status_code == 201, made.text
    return identifier


def favor(person_id, **changes):
    return {
        "operation_id": str(uuid4()),
        "id": str(uuid4()),
        "person_id": person_id,
        "direction": "they_helped",
        "what": "帮忙照看猫三天",
        "day": "2026-10-06",
    } | changes


def error(response):
    return response.status_code, response.json()["error"]["code"]


def test_favors_are_private_replayable_and_read_incrementally(postgres_engine, tmp_path):
    owner, other = actor(postgres_engine), actor(postgres_engine)
    client, _ = clients(postgres_engine, tmp_path)
    mom = person(client, owner)
    version = client.get("/api/v1/people", headers=headers(owner)).json()["version"]
    body = favor(mom, what="  寄来一箱冬笋 ")
    first = client.post("/api/v1/favors", headers=headers(owner), json=body)
    assert first.status_code == 201, first.text
    assert first.json()["favor"]["what"] == "寄来一箱冬笋"
    assert first.json()["favor"]["amount"] is None
    again = client.post("/api/v1/favors", headers=headers(owner), json=body)
    assert again.json() == first.json()
    changed = client.post("/api/v1/favors", headers=headers(owner), json=body | {"what": "别的"})
    assert error(changed) == (409, "idempotency_conflict")
    assert client.get("/api/v1/people", headers=headers(owner)).json()["version"] != version

    money = {"currency": "CNY", "currency_scale": 2, "amount_minor": "60000"}
    path = f"/api/v1/favors/{body['id']}"
    edited = client.patch(
        path,
        headers=headers(owner),
        json={"operation_id": str(uuid4()), "amount": money, "direction": "i_helped"},
    )
    assert edited.status_code == 200, edited.text
    assert edited.json()["favor"]["amount"] == money
    assert edited.json()["favor"]["what"] == "寄来一箱冬笋"
    for wrong in (
        {"amount": money | {"amount_minor": "0"}},
        {"amount": money | {"currency_scale": 3}},
        {"what": "  "},
        {"what": "两\n行"},
        {"day": None},
        {},
    ):
        refused = client.patch(
            path, headers=headers(owner), json={"operation_id": str(uuid4())} | wrong
        )
        assert refused.status_code == 422, (wrong, refused.text)

    # Nobody else can see it, change it, or write about somebody else's person.
    assert client.get("/api/v1/favors", headers=headers(other)).json()["items"] == []
    foreign = client.patch(
        path, headers=headers(other), json={"operation_id": str(uuid4()), "what": "x"}
    )
    assert error(foreign) == (404, "not_found")
    assert error(client.post("/api/v1/favors", headers=headers(other), json=favor(mom))) == (
        404,
        "not_found",
    )

    second = client.post("/api/v1/favors", headers=headers(owner), json=favor(mom)).json()
    page = client.get("/api/v1/favors?limit=1", headers=headers(owner)).json()
    assert [row["id"] for row in page["items"]] == [body["id"]]
    page = client.get(f"/api/v1/favors?after={page['next']}", headers=headers(owner)).json()
    assert [row["id"] for row in page["items"]] == [second["favor"]["id"]]
    assert page["next"] is None and page["revision"] == second["revision"]

    # While something is written about a person, the person is put away, not deleted.
    remove = {"operation_id": str(uuid4())}
    used = client.request("DELETE", f"/api/v1/persons/{mom}", headers=headers(owner), json=remove)
    assert error(used) == (409, "person_in_use")
    for row in (body["id"], second["favor"]["id"]):
        gone = client.request(
            "DELETE",
            f"/api/v1/favors/{row}",
            headers=headers(owner),
            json={"operation_id": str(uuid4())},
        )
        assert gone.status_code == 200 and gone.json()["favor"]["deleted"]
    left = client.get(f"/api/v1/favors?after={second['revision']}", headers=headers(owner)).json()[
        "items"
    ]
    assert len(left) == 2 and all(row["deleted"] and row["what"] is None for row in left)
    with Session(postgres_engine) as session:
        assert not any(session.scalars(select(Favor.what)))
    assert (
        client.request(
            "DELETE", f"/api/v1/persons/{mom}", headers=headers(owner), json=remove
        ).status_code
        == 200
    )


def test_favor_can_point_at_a_visible_bill_only(postgres_engine, tmp_path):
    owner, other = actor(postgres_engine), actor(postgres_engine)
    client, _ = clients(postgres_engine, tmp_path)
    mom = person(client, owner)
    bills = []
    for user in (owner, other):
        created = operation(user.book_id, "bill", expense(user.book_id))
        assert push(postgres_engine, user, created)[0]["status"] == "applied"
        bills.append(created["entity_id"])
    hung = client.post("/api/v1/favors", headers=headers(owner), json=favor(mom, bill_id=bills[0]))
    assert hung.status_code == 201 and hung.json()["favor"]["bill_id"] == bills[0]
    foreign = client.post(
        "/api/v1/favors", headers=headers(owner), json=favor(mom, bill_id=bills[1])
    )
    assert error(foreign) == (404, "not_found")


def test_lost_bill_access_keeps_favor_text_without_a_link(postgres_engine, tmp_path):
    owner, friend = actor(postgres_engine), actor(postgres_engine)
    client, _ = clients(postgres_engine, tmp_path)
    with client:
        invite(client, owner.book_id, owner, friend)
        mom = person(client, friend)
        created = operation(owner.book_id, "bill", expense(owner.book_id))
        assert push(postgres_engine, owner, created)[0]["status"] == "applied"
        url = "/api/v1/favors"
        me = headers(friend)
        body = favor(mom, bill_id=created["entity_id"])
        saved = client.post(url, headers=me, json=body).json()
        assert saved["favor"]["bill_id"] == created["entity_id"]
        revoke(postgres_engine, owner, friend)
        [item] = client.get(url, headers=me).json()["items"]
        assert item["what"] == body["what"] and item["bill_id"] is None
        replay = client.post(url, headers=me, json=body).json()
        assert replay["revision"] == saved["revision"] and replay["favor"] == item
        edited = client.patch(
            f"{url}/{body['id']}",
            headers=me,
            json={"operation_id": str(uuid4()), "what": "后来还帮忙浇花"},
        ).json()["favor"]
        assert edited["what"] == "后来还帮忙浇花" and edited["bill_id"] is None


def test_person_link_needs_consent_and_either_side_can_end_it(postgres_engine, tmp_path):
    owner, friend, stranger = (actor(postgres_engine) for _ in range(3))
    client, _ = clients(postgres_engine, tmp_path)
    mom = person(client, owner)

    def mine():
        rows = client.get("/api/v1/persons", headers=headers(owner)).json()["persons"]
        return next(row for row in rows if row["id"] == mom)

    def issue():
        made = client.post(f"/api/v1/persons/{mom}/link", headers=headers(owner))
        assert made.status_code == 201, made.text
        return {"token": made.json()["token"]}

    def ask(path, user, body):
        return client.post(f"/api/v1/person-links/{path}", headers=headers(user), json=body)

    assert client.post(f"/api/v1/persons/{mom}/link", headers=headers(friend)).status_code == 404
    old, link = issue(), issue()
    assert mine()["link_expires_at"] is not None
    assert error(ask("preview", friend, old)) == (422, "person_link_expired")
    assert error(ask("accept", owner, link)) == (409, "person_link_own")
    seen = ask("preview", friend, link)
    assert seen.status_code == 200, seen.text
    assert "妈妈" not in seen.text
    with Session(postgres_engine) as session:
        username = session.scalar(
            text("SELECT username FROM users WHERE id = :id"), {"id": owner.principal.user_id}
        )
        assert seen.json()["name"] == username

    before = client.get("/api/v1/people", headers=headers(owner)).json()["version"]
    assert ask("accept", friend, link).status_code == 204
    assert client.get("/api/v1/people", headers=headers(owner)).json()["version"] != before
    row = mine()
    assert row["linked_user_id"] == str(friend.principal.user_id)
    assert row["linked_name"] and row["link_expires_at"] is None
    assert error(ask("accept", stranger, link)) == (422, "person_link_expired")
    again = client.post(f"/api/v1/persons/{mom}/link", headers=headers(owner))
    assert error(again) == (409, "person_already_linked")

    listed = client.get("/api/v1/person-links", headers=headers(friend))
    assert "妈妈" not in listed.text
    known = listed.json()["items"]
    assert [item["name"] for item in known] == [username]
    path = f"/api/v1/person-links/{known[0]['id']}"
    assert client.delete(path, headers=headers(stranger)).status_code == 404
    assert client.delete(path, headers=headers(friend)).status_code == 204
    assert mine()["linked_user_id"] is None
    assert client.get("/api/v1/person-links", headers=headers(friend)).json()["items"] == []

    # The owner removes the mark: the consent ends with it.
    assert ask("accept", friend, issue()).status_code == 204
    cleared = client.patch(
        f"/api/v1/persons/{mom}",
        headers=headers(owner),
        json={"operation_id": str(uuid4()), "linked_user_id": None},
    )
    assert cleared.status_code == 200
    assert client.get("/api/v1/person-links", headers=headers(friend)).json()["items"] == []
    late = issue()
    with Session(postgres_engine) as session, session.begin():
        session.scalar(select(PersonLink).where(PersonLink.revoked_at.is_(None))).expires_at = (
            now() - timedelta(seconds=1)
        )
    assert error(ask("accept", friend, late)) == (422, "person_link_expired")
    withdrawn = issue()
    assert client.delete(f"/api/v1/persons/{mom}/link", headers=headers(owner)).status_code == 204
    assert error(ask("accept", friend, withdrawn)) == (422, "person_link_expired")


def test_marking_someone_in_the_same_book_stays_unknown_to_them(postgres_engine, tmp_path):
    owner, friend = actor(postgres_engine), actor(postgres_engine)
    client, _ = clients(postgres_engine, tmp_path)
    mom = person(client, owner)
    invite(client, owner.book_id, owner, friend)
    marked = client.patch(
        f"/api/v1/persons/{mom}",
        headers=headers(owner),
        json={"operation_id": str(uuid4()), "linked_user_id": str(friend.principal.user_id)},
    )
    assert marked.status_code == 200 and marked.json()["persons"][0]["linked_name"]
    assert client.get("/api/v1/person-links", headers=headers(friend)).json()["items"] == []
