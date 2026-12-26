"""Prepare attachment copies independently of the fenced ledger transaction."""

from dataclasses import dataclass
from datetime import timedelta
from hashlib import sha256
from uuid import UUID, uuid5

from sqlalchemy.orm import Session

from flowtrace_server.attachments.models import Attachment
from flowtrace_server.attachments.storage import AttachmentStore
from flowtrace_server.auth.errors import ApiError
from flowtrace_server.auth.service import now
from flowtrace_server.jobs.store import leased_job
from flowtrace_server.people.models import BookDeparture
from flowtrace_server.sync.common import lock_scopes

from .departures import select_departure_batch
from .models import BookMembership


@dataclass(frozen=True)
class Copy:
    source_id: UUID
    source_key: str
    clone_id: UUID
    clone_key: str
    checksum: str
    size: int


def prepare_departure_files(engine, settings, lease):
    with Session(engine) as session, session.begin():
        job = leased_job(session, lease)
        record = session.get(BookDeparture, UUID(job.payload["departure_id"]))
        if record is None or record.user_id != job.owner_user_id or record.book_id != job.scope_id:
            raise ApiError("job_payload_invalid", 422)
        if record.mode != "return" or record.state != "running":
            return {}
        lock_scopes(session, {record.book_id, record.target_book_id})
        member = session.get(BookMembership, (record.book_id, record.user_id))
        bills, _ = select_departure_batch(session, record, member)
        identifiers = {
            UUID(value) for bill in bills for value in bill.payload.get("attachment_ids", ())
        }
        copies = []
        for identifier in sorted(identifiers):
            source = session.get(Attachment, identifier)
            if source is None or source.scope_id != record.book_id or source.status != "ready":
                raise ApiError("attachment_not_ready", 503)
            clone_id = uuid5(record.id, str(identifier))
            clone = session.get(Attachment, clone_id, with_for_update=True)
            key = sha256(clone_id.bytes).hexdigest()
            if clone is None:
                clone = Attachment(
                    id=clone_id,
                    upload_id=clone_id,
                    scope_id=record.target_book_id,
                    created_by=record.user_id,
                    storage_key=key,
                    sha256=source.sha256,
                    size_bytes=source.size_bytes,
                    media_type=source.media_type,
                    status="pending",
                    created_at=now(),
                    upload_expires_at=now() + timedelta(days=1),
                    width=source.width,
                    height=source.height,
                )
                session.add(clone)
            elif clone.status == "ready":
                copies.append(
                    Copy(
                        identifier,
                        source.storage_key,
                        clone_id,
                        key,
                        source.sha256,
                        source.size_bytes,
                    )
                )
                continue
            elif clone.status != "pending":
                raise ApiError("attachment_not_ready", 503)
            clone.upload_expires_at = now() + timedelta(days=1)
            copies.append(
                Copy(
                    identifier, source.storage_key, clone_id, key, source.sha256, source.size_bytes
                )
            )
    if not copies:
        return {}
    storage = AttachmentStore(settings.data_directory / "attachments")
    for item in copies:
        storage.copy_verified(item.source_key, item.clone_key, item.checksum, item.size)
    with Session(engine) as session, session.begin():
        leased_job(session, lease)
        for item in copies:
            clone = session.get(Attachment, item.clone_id, with_for_update=True)
            if clone is None or clone.status not in {"pending", "ready"}:
                raise ApiError("attachment_not_ready", 503)
            if clone.status == "pending":
                clone.status = "ready"
                clone.ready_at = clone.orphaned_at = now()
    return {item.source_id: item.clone_id for item in copies}
