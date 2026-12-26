from datetime import date, datetime
from uuid import UUID

from sqlalchemy import (
    BigInteger,
    CheckConstraint,
    DateTime,
    ForeignKey,
    Index,
    LargeBinary,
    SmallInteger,
    String,
    UniqueConstraint,
    text,
)
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import Mapped, mapped_column

from flowtrace_server.persistence.models import Base


class UserAvatar(Base):
    __tablename__ = "user_avatars"
    __table_args__ = (
        CheckConstraint(
            "size_bytes BETWEEN 1 AND 65536 AND size_bytes = octet_length(content)",
            name="ck_avatar_size",
        ),
    )
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"), primary_key=True)
    content: Mapped[bytes] = mapped_column(LargeBinary)
    sha256: Mapped[str] = mapped_column(String(64))
    size_bytes: Mapped[int]
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))


class BookRequest(Base):
    __tablename__ = "book_requests"
    __table_args__ = (
        CheckConstraint(
            "(kind = 'invite' AND invite_id IS NOT NULL AND subject_user_id IS NULL) OR "
            "(kind = 'remove' AND invite_id IS NULL AND subject_user_id IS NOT NULL)",
            name="ck_book_request_subject",
        ),
        CheckConstraint(
            "state IN ('open','approved','declined','cancelled')", name="ck_book_request_state"
        ),
        Index(
            "ix_book_requests_open_invite",
            "invite_id",
            unique=True,
            postgresql_where=text("state = 'open' AND kind = 'invite'"),
        ),
        Index(
            "ix_book_requests_open_remove",
            "book_id",
            "subject_user_id",
            unique=True,
            postgresql_where=text("state = 'open' AND kind = 'remove'"),
        ),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True)
    book_id: Mapped[UUID] = mapped_column(ForeignKey("books.id"))
    kind: Mapped[str] = mapped_column(String(6))
    invite_id: Mapped[UUID | None] = mapped_column(ForeignKey("book_invites.id"))
    subject_user_id: Mapped[UUID | None] = mapped_column(ForeignKey("users.id"))
    created_by: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    state: Mapped[str] = mapped_column(String(9))
    decided_by: Mapped[UUID | None] = mapped_column(ForeignKey("users.id"))
    decided_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class Person(Base):
    __tablename__ = "persons"
    __table_args__ = (Index("ix_persons_user", "user_id"),)
    id: Mapped[UUID] = mapped_column(primary_key=True)
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    name: Mapped[str] = mapped_column(String(40))
    linked_user_id: Mapped[UUID | None] = mapped_column(ForeignKey("users.id"))
    archived_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    revision: Mapped[int] = mapped_column(BigInteger)


class PersonState(Base):
    __tablename__ = "person_state"
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"), primary_key=True)
    revision: Mapped[int] = mapped_column(BigInteger)


class PersonReceipt(Base):
    __tablename__ = "person_receipts"
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"), primary_key=True)
    operation_id: Mapped[UUID] = mapped_column(primary_key=True)
    content_hash: Mapped[str] = mapped_column(String(64))
    result: Mapped[dict] = mapped_column(JSONB)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))


class Favor(Base):
    """Something people did for each other. It is never added up or shared."""

    __tablename__ = "favors"
    __table_args__ = (
        CheckConstraint("direction IN ('they_helped','i_helped')", name="ck_favor_direction"),
        CheckConstraint(
            "(amount_minor IS NULL AND currency IS NULL AND currency_scale IS NULL) OR "
            "(amount_minor > 0 AND currency IS NOT NULL AND currency_scale IS NOT NULL)",
            name="ck_favor_amount",
        ),
        CheckConstraint("deleted = (what = '')", name="ck_favor_what"),
        Index("ix_favors_user_revision", "user_id", "revision"),
        Index("ix_favors_person", "person_id"),
        Index("ix_favors_bill", "bill_id", postgresql_where=text("bill_id IS NOT NULL")),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True)
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    person_id: Mapped[UUID] = mapped_column(ForeignKey("persons.id", ondelete="CASCADE"))
    direction: Mapped[str] = mapped_column(String(11))
    what: Mapped[str] = mapped_column(String(200))
    day: Mapped[date]
    amount_minor: Mapped[int | None] = mapped_column(BigInteger)
    currency: Mapped[str | None] = mapped_column(String(3))
    currency_scale: Mapped[int | None] = mapped_column(SmallInteger)
    bill_id: Mapped[UUID | None] = mapped_column(
        ForeignKey("sync_entities.id", ondelete="SET NULL")
    )
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    revision: Mapped[int] = mapped_column(BigInteger)
    deleted: Mapped[bool] = mapped_column(server_default=text("false"))


class PersonLink(Base):
    """A one-use code. Once used, the row is the other person's consent."""

    __tablename__ = "person_links"
    __table_args__ = (
        CheckConstraint("(used_by IS NULL) = (used_at IS NULL)", name="ck_person_link_used"),
        Index(
            "ix_person_links_live",
            "person_id",
            unique=True,
            postgresql_where=text("revoked_at IS NULL"),
        ),
        Index("ix_person_links_used", "used_by", postgresql_where=text("revoked_at IS NULL")),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True)
    person_id: Mapped[UUID] = mapped_column(ForeignKey("persons.id", ondelete="CASCADE"))
    token_hash: Mapped[str] = mapped_column(String(64), unique=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    used_by: Mapped[UUID | None] = mapped_column(ForeignKey("users.id"))
    used_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    revoked_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class BookDeparture(Base):
    __tablename__ = "book_departures"
    __table_args__ = (
        CheckConstraint("reason IN ('left','removed','closed')", name="ck_book_departure_reason"),
        CheckConstraint("mode IN ('return','wipe')", name="ck_book_departure_mode"),
        CheckConstraint("state IN ('running','done')", name="ck_book_departure_state"),
        Index(
            "ix_book_departures_running",
            "book_id",
            "user_id",
            unique=True,
            postgresql_where=text("state = 'running'"),
        ),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True)
    book_id: Mapped[UUID] = mapped_column(ForeignKey("books.id"))
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    reason: Mapped[str] = mapped_column(String(8))
    mode: Mapped[str] = mapped_column(String(6))
    target_book_id: Mapped[UUID | None] = mapped_column(ForeignKey("books.id"))
    state: Mapped[str] = mapped_column(String(7))
    bill_count: Mapped[int] = mapped_column(BigInteger)
    started_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    finished_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class DepartedBill(Base):
    __tablename__ = "departed_bills"
    __table_args__ = (
        UniqueConstraint("book_id", "bill_id", name="uq_departed_bill_book"),
        CheckConstraint("octet_length(data::text) <= 8192", name="ck_departed_bill_size"),
        Index("ix_departed_bills_departure_page", "departure_id", "position"),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True)
    departure_id: Mapped[UUID] = mapped_column(ForeignKey("book_departures.id", ondelete="CASCADE"))
    book_id: Mapped[UUID] = mapped_column(ForeignKey("books.id"))
    # Not a foreign key: the snapshot stays when the bill itself is erased.
    bill_id: Mapped[UUID]
    business_date: Mapped[date]
    position: Mapped[int] = mapped_column(BigInteger)
    data: Mapped[dict] = mapped_column(JSONB)
    person_name: Mapped[str | None] = mapped_column(String(40))


class BookActivity(Base):
    """One line of what happened in a book while several people used it."""

    __tablename__ = "book_activities"
    __table_args__ = (
        CheckConstraint("seq > 0", name="ck_book_activity_seq"),
        CheckConstraint("octet_length(data::text) <= 4096", name="ck_book_activity_size"),
        Index(
            "ix_book_activities_entity",
            "book_id",
            "entity_id",
            postgresql_where=text("entity_id IS NOT NULL"),
        ),
    )
    book_id: Mapped[UUID] = mapped_column(ForeignKey("books.id"), primary_key=True)
    seq: Mapped[int] = mapped_column(BigInteger, primary_key=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    actor_id: Mapped[UUID | None] = mapped_column(ForeignKey("users.id"))
    kind: Mapped[str] = mapped_column(String(24))
    entity_id: Mapped[UUID | None]
    data: Mapped[dict] = mapped_column(JSONB)
