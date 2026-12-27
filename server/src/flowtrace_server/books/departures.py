"""Durable, bounded departures and their read-only book snapshots."""

from collections import defaultdict
from copy import deepcopy
from datetime import date
from itertools import islice
from json import dumps
from uuid import UUID, uuid4, uuid5

from sqlalchemy import delete, func, select

from flowtrace_server.admin.service import audit
from flowtrace_server.attachments.models import Attachment, AttachmentRef
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.models import User
from flowtrace_server.auth.service import now
from flowtrace_server.domain.attribution import PAYER_BILL_TYPES, counts_for_payer
from flowtrace_server.domain.money import checked_minor, parse_minor
from flowtrace_server.jobs.store import enqueue
from flowtrace_server.people.models import BookDeparture, DepartedBill, Person
from flowtrace_server.profiles.service import verify_current_password
from flowtrace_server.sync.attribution import account_scopes
from flowtrace_server.sync.common import PendingEvent, RetryScopeSet, lock_scopes, write_changes
from flowtrace_server.sync.models import LedgerEntry, SyncEntity
from flowtrace_server.sync.service import initialize_book_sync

from .activities import forget_bills
from .activities import record as record_activity
from .membership import active_members, change_permission, settle_membership
from .models import Book, BookMembership, SyncScope


def _live_bills(book_id):
    return select(SyncEntity).where(
        SyncEntity.scope_id == book_id,
        SyncEntity.entity_type == "bill",
        SyncEntity.deleted.is_(False),
    )


def _payer_counts(member, bill):
    return bill.payer_user_id == member.user_id and counts_for_payer(
        bill.payer_confirmed,
        member.proxy_consent,
        member.proxy_until,
        bill.payer_set_at,
    )


def follows_member(session, bill, member):
    actor = member.user_id
    scopes = account_scopes(session, bill.payload)
    if any(scope.kind == "book" or scope.owner_user_id != actor for scope in scopes):
        return False
    return (
        bool(scopes)
        or _payer_counts(member, bill)
        or (bill.recorded_by_user_id == actor and bill.payer_user_id is None)
    )


def departure_candidates(session, member):
    query = (
        _live_bills(member.book_id)
        .order_by(SyncEntity.id)
        .execution_options(yield_per=100, populate_existing=True)
    )
    for bill in session.scalars(query):
        if follows_member(session, bill, member):
            yield bill


def _running(session, book_id):
    return session.scalar(
        select(BookDeparture.id)
        .where(
            BookDeparture.book_id == book_id,
            BookDeparture.state == "running",
        )
        .limit(1)
    )


def _personal_book(session, source, actor, book_id, name, *, currency=None):
    if session.get(SyncScope, book_id) is not None:
        raise ApiError("id_conflict", 409)
    record = Book(
        id=book_id,
        owner_user_id=actor,
        name=name,
        currency=currency or source.currency,
        timezone=source.timezone,
        month_start_day=source.month_start_day,
        shared=False,
        deleted=False,
        created_at=now(),
    )
    session.add(record)
    session.flush()
    session.add_all(
        [
            BookMembership(
                book_id=book_id, user_id=actor, role="owner", active=True, joined_at=now()
            ),
            SyncScope(
                id=book_id,
                kind="book",
                owner_user_id=actor,
                book_id=book_id,
                revision=0,
                permission_version=1,
            ),
        ]
    )
    session.get(SyncScope, actor).permission_version += 1
    session.flush()
    initialize_book_sync(session, record)
    return record


def _target(session, source, actor, book_id):
    book = session.get(Book, book_id, populate_existing=True)
    if (
        book is None
        or book.id == source.id
        or book.deleted
        or book.currency != source.currency
        or {member.user_id for member in active_members(session, book.id)} != {actor}
    ):
        raise ApiError("leave_target_invalid", 422)
    return book


def finish_membership(session, book_id, member, *, removed=False):
    stamp = now()
    member.active = False
    member.left_at = stamp
    user = session.get(User, member.user_id)
    # Written for whoever stays, even when that is one person.
    record_activity(
        session,
        book_id,
        None if removed else member.user_id,
        "member.closed" if user.erasure_started else "member.removed" if removed else "member.left",
        entity_id=member.user_id,
    )
    # A closing account leaves no name behind.
    member.left_name = None if user.erasure_started else (user.display_name or user.username)[:40]
    change_permission(session, member.book_id, member.user_id)
    settle_membership(session, member.book_id, member.user_id)
    audit(session, member.user_id, "book.departed", book_id)


def queue_departure(session, record, *, restored_epoch=None):
    key = f"{record.id}:{record.bill_count}"
    if restored_epoch is not None:
        # The pre-restore job belongs to the old epoch and cannot be claimed.
        key += f":{restored_epoch}"
    return enqueue(
        session,
        kind="book_leave",
        occurrence_key=key,
        owner_user_id=record.user_id,
        scope_id=record.book_id,
        payload={"departure_id": str(record.id)},
    )


def start_departure(
    session,
    member,
    *,
    actor,
    mode,
    target_id=None,
    new_id=None,
    new_name=None,
    password=None,
    removed=False,
    closing=False,
):
    source = session.get(Book, member.book_id, populate_existing=True)
    if _running(session, source.id) is not None:
        raise ApiError("book_leaving", 409)
    if len(active_members(session, source.id)) <= 1:
        raise ApiError("book_last_member", 409)
    if closing:
        pass  # The password was checked once for the whole account.
    elif mode == "wipe":
        verify_current_password(session.get(User, member.user_id), password)
    elif target_id is not None:
        _target(session, source, member.user_id, target_id)
    else:
        target_id = _personal_book(session, source, member.user_id, new_id, new_name).id
    stamp = now()
    record = BookDeparture(
        id=uuid4(),
        book_id=source.id,
        user_id=member.user_id,
        reason="closed" if closing else "removed" if removed else "left",
        mode=mode,
        target_book_id=target_id,
        state="running",
        bill_count=0,
        started_at=stamp,
    )
    session.add(record)
    if member.proxy_consent == "on":
        member.proxy_consent, member.proxy_until = "off", stamp
    source.people_version += 1
    session.flush()
    audit(session, actor, "book.departure_started", source.id)
    if next(departure_candidates(session, member), None) is None:
        record.state, record.finished_at = "done", now()
        finish_membership(session, record.book_id, member, removed=removed)
    else:
        if removed:
            finish_membership(session, record.book_id, member, removed=True)
        queue_departure(session, record)
    return record


def remove_approved_member(session, member, actor):
    book = session.get(Book, member.book_id)
    return start_departure(
        session,
        member,
        actor=actor,
        mode="return",
        new_id=uuid4(),
        new_name=book.name,
        removed=True,
    )


def guard_departing_bill(session, entity):
    identifier = _running(session, entity.scope_id)
    if identifier is not None:
        departure = session.get(BookDeparture, identifier)
        member = session.get(BookMembership, (entity.scope_id, departure.user_id))
        if follows_member(session, entity, member):
            raise ApiError("book_leaving", 409)


def _reference_name(session, identifier):
    row = session.get(SyncEntity, UUID(identifier)) if identifier else None
    return row.payload["name"] if row is not None else None


def _snapshot(session, record, bill, position):
    from flowtrace_server.sync.attribution import payer_value
    from flowtrace_server.sync.projections import public_bill

    payload = bill.payload
    public = public_bill(session, bill)
    data = {
        **{key: payload[key] for key in ("bill_type", "money", "business_date", "note")},
        "category_name": _reference_name(session, payload.get("category_id")),
        "tags": [_reference_name(session, tag) for tag in payload.get("tag_ids", ())],
        "payer": payer_value(bill),
        "recorded_by": str(bill.recorded_by_user_id) if bill.recorded_by_user_id else None,
        "refund_source_minor": public.get("source_summary", {}).get("refund_source_minor"),
        "reimbursement_source_minor": public.get("source_summary", {}).get(
            "reimbursement_source_minor"
        ),
        "image_count": len(payload.get("attachment_ids", ())),
    }
    while len(dumps(data, ensure_ascii=False).encode("utf-8")) > 8000:
        if data["tags"]:
            data["tags"].pop()
            data["tags_truncated"] = True
        else:
            data["note"] = data["note"][: len(data["note"]) * 3 // 4]
            data["note_truncated"] = True
    person = session.get(Person, bill.payer_person_id) if bill.payer_person_id else None
    session.execute(
        delete(DepartedBill).where(
            DepartedBill.book_id == record.book_id, DepartedBill.bill_id == bill.id
        )
    )
    session.add(
        DepartedBill(
            id=uuid4(),
            departure_id=record.id,
            book_id=record.book_id,
            bill_id=bill.id,
            business_date=date.fromisoformat(payload["business_date"]),
            position=position,
            data=data,
            person_name=person.name if person and record.reason != "closed" else None,
        )
    )


def _copy_reference(session, target_id, identifier, events, cache):
    if identifier is None:
        return None
    if identifier in cache:
        return cache[identifier]
    old = session.get(SyncEntity, UUID(identifier))
    payload = deepcopy(old.payload)
    for key in ("parent_id", "group_id"):
        if key in payload:
            payload[key] = _copy_reference(session, target_id, payload[key], events, cache)
    if "book_id" in payload:
        payload["book_id"] = str(target_id)
    candidates = session.scalars(
        select(SyncEntity)
        .where(
            SyncEntity.scope_id == target_id,
            SyncEntity.entity_type == old.entity_type,
            SyncEntity.deleted.is_(False),
            SyncEntity.payload["name"].astext == payload["name"],
        )
        .order_by(SyncEntity.id)
    )
    same = next(
        (
            candidate
            for candidate in candidates
            if all(
                candidate.payload.get(key) == payload.get(key)
                for key in ("kind", "parent_id", "group_id")
            )
        ),
        None,
    )
    if same is None:
        from flowtrace_server.sync.projections import entity_event

        same = SyncEntity(
            id=uuid4(),
            scope_id=target_id,
            entity_type=old.entity_type,
            revision=1,
            deleted=False,
            payload=payload,
            created_at=now(),
            updated_at=now(),
        )
        session.add(same)
        session.flush()
        events.append(entity_event(session, same))
    cache[identifier] = str(same.id)
    return cache[identifier]


def _related_rows(session, bill):
    if bill.payload["bill_type"] == "expense":
        return list(
            session.scalars(
                select(SyncEntity)
                .where(
                    SyncEntity.entity_type == "bill",
                    SyncEntity.deleted.is_(False),
                    SyncEntity.payload.contains(
                        {"allocations": [{"source_bill_id": str(bill.id)}]}
                    ),
                )
                .order_by(SyncEntity.id)
                .execution_options(populate_existing=True)
            )
        )
    return [
        session.get(SyncEntity, UUID(item["source_bill_id"]), populate_existing=True)
        for item in bill.payload.get("allocations", ())
    ]


def select_departure_batch(session, record, member):
    bills = list(islice(departure_candidates(session, member), 10))
    selected = {bill.id for bill in bills}
    relations = {}
    # Keep both sides of an allocation in the same transaction when they move together.
    for bill in bills:
        related = _related_rows(session, bill)
        relations[bill.id] = related
        if record.mode == "return":
            for other in related:
                if (
                    other is not None
                    and not other.deleted
                    and other.id not in selected
                    and other.scope_id == record.book_id
                    and follows_member(session, other, member)
                ):
                    selected.add(other.id)
                    bills.append(other)
    return bills, relations


def detach(receipt, source):
    payload = deepcopy(receipt.payload)
    removed = [row for row in payload["allocations"] if row["source_bill_id"] == str(source.id)]
    if not removed:
        return False
    payload["allocations"] = [row for row in payload["allocations"] if row not in removed]
    if payload["allocations"]:
        payload["income_component_minor"] = str(
            checked_minor(
                parse_minor(payload["income_component_minor"])
                + sum(parse_minor(row["receipt_amount_minor"]) for row in removed)
            )
        )
    else:
        payload["bill_type"] = "income"
        payload["income_component_minor"] = "0"
        payload["category_id"] = None
    receipt.payload = payload
    return True


def changed_events(session, bill):
    """What everyone who can see this live bill has to hear about it."""
    from flowtrace_server.sync.projections import entity_event, private_finance

    events = [entity_event(session, bill)]
    for scope in account_scopes(session, bill.payload):
        if scope.kind == "user":
            data = private_finance(session, bill, scope.owner_user_id)
            events.append(PendingEvent(scope.id, "bill", bill.id, bill.revision, False, data))
    return events


def _drop_refs(session, bill):
    ids = list(
        session.scalars(select(AttachmentRef.attachment_id).where(AttachmentRef.bill_id == bill.id))
    )
    session.execute(delete(AttachmentRef).where(AttachmentRef.bill_id == bill.id))
    for identifier in ids:
        row = session.get(Attachment, identifier, with_for_update=True)
        if (
            session.scalar(
                select(AttachmentRef.bill_id)
                .where(AttachmentRef.attachment_id == identifier)
                .limit(1)
            )
            is None
        ):
            row.orphaned_at = now()
    return ids


def _rehome(session, record, bill, member, events, references, attachments):
    from flowtrace_server.sync.book_move import relocate_bill

    payload = deepcopy(bill.payload)
    target = record.target_book_id
    payload["book_id"] = str(target)
    payload["category_id"] = _copy_reference(
        session, target, payload["category_id"], events, references
    )
    payload["tag_ids"] = [
        _copy_reference(session, target, tag, events, references) for tag in payload["tag_ids"]
    ]
    if payload.get("fee") is not None:
        payload["fee"]["category_id"] = _copy_reference(
            session, target, payload["fee"]["category_id"], events, references
        )
    if payload.get("attachment_ids"):
        new_ids = [attachments.get(UUID(identifier)) for identifier in payload["attachment_ids"]]
        if any(identifier is None for identifier in new_ids):
            raise ApiError("book_leave_attachment_pending", 503)
        _drop_refs(session, bill)
        for identifier in new_ids:
            row = session.get(Attachment, identifier, with_for_update=True)
            if row is None or row.scope_id != target or row.status != "ready":
                raise ApiError("attachment_not_ready", 503)
            session.add(AttachmentRef(bill_id=bill.id, attachment_id=identifier))
            row.orphaned_at = None
        payload["attachment_ids"] = [str(identifier) for identifier in new_ids]
    if _payer_counts(member, bill):
        bill.payer_confirmed = True
    elif bill.payer_user_id is None and payload["bill_type"] in PAYER_BILL_TYPES:
        payload["flags"] = {
            **payload["flags"],
            "exclude_from_statistics": True,
            "exclude_from_budget": True,
        }
    relocate_bill(session, bill, payload, target)
    if bill.payer_person_id is not None:
        session.get(Book, target).people_version += 1


def _adjustment(session, record, account_id, delta, events):
    from flowtrace_server.domain.timezone_rules import instant_business_date
    from flowtrace_server.sync.commands import _touch
    from flowtrace_server.sync.projections import entity_event, private_finance

    if delta == 0:
        return
    account = session.get(SyncEntity, account_id)
    money = account.payload["opening"]
    identifier = uuid5(record.id, str(account_id))
    adjustment = session.get(SyncEntity, identifier)
    entry = session.scalar(select(LedgerEntry).where(LedgerEntry.bill_id == identifier))
    accumulated = checked_minor(delta + (entry.amount_minor if entry else 0))
    if entry is not None:
        session.delete(entry)
        session.flush()
    if adjustment is None:
        last_bill = (
            select(func.max(SyncEntity.created_at))
            .where(
                SyncEntity.scope_id == Book.id,
                SyncEntity.entity_type == "bill",
                SyncEntity.deleted.is_(False),
                SyncEntity.payload["bill_type"].astext != "balance_adjustment",
            )
            .correlate(Book)
            .scalar_subquery()
        )
        candidates = list(
            session.scalars(
                select(Book)
                .join(
                    BookMembership,
                    BookMembership.book_id == Book.id,
                )
                .where(
                    BookMembership.user_id == record.user_id,
                    BookMembership.active.is_(True),
                    Book.deleted.is_(False),
                    Book.currency == money["currency"],
                    Book.id != record.book_id,
                )
                .order_by(last_bill.desc().nulls_last(), Book.created_at.desc(), Book.id)
            )
        )
        book = next((row for row in candidates if len(active_members(session, row.id)) == 1), None)
        if book is None:
            source = session.get(Book, record.book_id)
            book_id = uuid5(record.id, "adjustments-" + money["currency"])
            book = session.get(Book, book_id)
            if book is None:
                book = _personal_book(
                    session,
                    source,
                    record.user_id,
                    book_id,
                    source.name,
                    currency=money["currency"],
                )
        adjustment = SyncEntity(
            id=identifier,
            scope_id=book.id,
            entity_type="bill",
            revision=1,
            deleted=False,
            recorded_by_user_id=record.user_id,
            payload={},
            created_at=now(),
            updated_at=now(),
        )
        session.add(adjustment)
    else:
        book = session.get(Book, adjustment.scope_id)
        _touch(adjustment)
    adjustment.deleted = accumulated == 0
    if accumulated != 0:
        from flowtrace_server.sync.schemas import BillPayload, bill_storage_payload

        stamp = record.started_at.isoformat()
        payload = BillPayload(
            bill_type="balance_adjustment",
            money={**money, "amount_minor": str(abs(accumulated))},
            book_id=str(book.id),
            account_id=str(account.id),
            business_date=instant_business_date(stamp, book.timezone),
            business_timezone=book.timezone,
            target_balance_minor=str(account.balance_minor),
            occurred_at=stamp,
            flags={"exclude_from_statistics": True, "exclude_from_budget": True},
            note=f"退出「{session.get(Book, record.book_id).name}」时勾销",
        )
        adjustment.payload = bill_storage_payload(payload)
        session.flush()
        session.add(
            LedgerEntry(
                id=uuid4(),
                bill_id=identifier,
                account_id=account_id,
                book_id=book.id,
                component="principal",
                amount_minor=accumulated,
                currency=money["currency"],
                currency_scale=money["currency_scale"],
                business_date=date.fromisoformat(payload.business_date),
            )
        )
    session.flush()
    events.append(entity_event(session, adjustment))
    data = None if adjustment.deleted else private_finance(session, adjustment, record.user_id)
    events.append(
        PendingEvent(record.user_id, "bill", identifier, adjustment.revision, data is None, data)
    )


def _relation_scopes(session, record, bills, relations):
    scopes = {record.book_id, record.user_id}
    if record.target_book_id is not None:
        scopes.add(record.target_book_id)
    for bill in [*bills, *[row for rows in relations.values() for row in rows if row is not None]]:
        scopes.add(bill.scope_id)
        scopes.update(scope.id for scope in account_scopes(session, bill.payload))
    if record.mode == "wipe":
        scopes.update(
            session.scalars(
                select(BookMembership.book_id).where(
                    BookMembership.user_id == record.user_id, BookMembership.active.is_(True)
                )
            )
        )
    return scopes


def departure_batch(session, job, attachments):
    from flowtrace_server.sync.commands import _touch
    from flowtrace_server.sync.projections import entity_event, private_finance

    if set(job.payload) != {"departure_id"}:
        raise ApiError("job_payload_invalid", 422)
    record = session.get(BookDeparture, UUID(job.payload["departure_id"]))
    if record is None or record.user_id != job.owner_user_id or record.book_id != job.scope_id:
        raise ApiError("job_payload_invalid", 422)
    member = session.get(BookMembership, (record.book_id, record.user_id))
    if member is None:
        raise ApiError("job_permission_changed", 403)
    if record.state == "done":
        return {"code": "book_leave_done", "artifact_id": str(record.id)}
    if not member.active and record.reason != "removed":
        raise ApiError("job_permission_changed", 403)
    bills, relations = select_departure_batch(session, record, member)
    wanted = _relation_scopes(session, record, bills, relations)
    scopes = lock_scopes(session, wanted)
    session.refresh(record)
    session.refresh(member)
    if record.state != "running":
        return {"code": "book_leave_done", "artifact_id": str(record.id)}
    if record.mode == "return":
        _target(session, session.get(Book, record.book_id), record.user_id, record.target_book_id)
    current, relations = select_departure_batch(session, record, member)
    if [bill.id for bill in current] != [bill.id for bill in bills]:
        raise RetryScopeSet
    if not _relation_scopes(session, record, current, relations).issubset(scopes):
        raise RetryScopeSet
    events, touched, references, deltas = [], {}, {}, defaultdict(int)
    for position, bill in enumerate(current, start=record.bill_count + 1):
        _snapshot(session, record, bill, position)
    moving = {bill.id for bill in current}
    # Only the last snapshot stays behind, not the story of each bill.
    forget_bills(session, record.book_id, moving)
    for bill in current:
        for other in relations[bill.id]:
            if other is None or other.deleted:
                continue
            keep = record.mode == "return" and (
                other.scope_id == record.target_book_id
                or (other.scope_id == record.book_id and follows_member(session, other, member))
            )
            if keep:
                if other.id not in moving and other.scope_id == record.target_book_id:
                    touched[other.id] = other
            else:
                source, receipt = (
                    (bill, other) if bill.payload["bill_type"] == "expense" else (other, bill)
                )
                if detach(receipt, source):
                    touched[receipt.id] = receipt
                    touched[source.id] = source
    owners_by_bill = {}
    for bill in current:
        original = bill.scope_id
        owners_by_bill[bill.id] = {
            scope.owner_user_id
            for scope in account_scopes(session, bill.payload)
            if scope.kind == "user"
        }
        if record.mode == "return":
            _rehome(session, record, bill, member, events, references, attachments)
            events.append(PendingEvent(original, "bill", bill.id, bill.revision, True, None))
        else:
            for row in session.scalars(select(LedgerEntry).where(LedgerEntry.bill_id == bill.id)):
                deltas[row.account_id] += row.amount_minor
                session.delete(row)
            _drop_refs(session, bill)
            _touch(bill)
            bill.deleted = True
        touched.pop(bill.id, None)
    session.flush()
    for bill in current:
        events.append(entity_event(session, bill))
        for owner in owners_by_bill[bill.id]:
            data = None if bill.deleted else private_finance(session, bill, owner)
            events.append(PendingEvent(owner, "bill", bill.id, bill.revision, data is None, data))
    for bill in touched.values():
        _touch(bill)
        events.extend(changed_events(session, bill))
    # The accounts of a closing person go away too, so there is nothing to keep level.
    for account, delta in sorted(deltas.items()) if record.reason != "closed" else ():
        _adjustment(session, record, account, delta, events)
    if events:
        for identifier in {event.scope_id for event in events} - scopes.keys():
            # This transaction can only introduce its own newly created personal book.
            scopes[identifier] = session.get(SyncScope, identifier)
        unique = {(event.scope_id, event.entity_type, event.entity_id): event for event in events}
        # A single connected set can exceed one sync commit. Persist its projections
        # together with the ledger transaction while keeping each sync commit bounded.
        pending = list(unique.values())
        for offset in range(0, len(pending), 180):
            write_changes(session, scopes, pending[offset : offset + 180])
    record.bill_count += len(current)
    session.flush()
    session.get(Book, record.book_id).people_version += 1
    more = next(departure_candidates(session, member), None) is not None
    if more:
        queue_departure(session, record)
    else:
        record.state, record.finished_at = "done", now()
        if member.active:
            finish_membership(session, record.book_id, member)
    return {
        "code": "book_leave_progress" if more else "book_leave_done",
        "artifact_id": str(record.id),
        "created_count": len(current),
    }
