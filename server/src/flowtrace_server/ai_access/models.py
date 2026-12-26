from datetime import datetime
from uuid import UUID

from sqlalchemy import (
    BigInteger,
    CheckConstraint,
    DateTime,
    ForeignKey,
    Index,
    String,
    UniqueConstraint,
)
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import Mapped, mapped_column

from flowtrace_server.persistence.models import Base


class AiKey(Base):
    """The limits of one ``mcp`` session. Its secret exists only as the session's hash."""

    __tablename__ = "ai_keys"
    __table_args__ = (
        CheckConstraint("jsonb_typeof(permissions)='array'", name="ck_ai_key_permissions"),
        CheckConstraint(
            "jsonb_typeof(book_ids)='array' AND all_books = (jsonb_array_length(book_ids)=0)",
            name="ck_ai_key_books",
        ),
    )
    session_id: Mapped[UUID] = mapped_column(ForeignKey("sessions.id"), primary_key=True)
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"), index=True)
    name: Mapped[str] = mapped_column(String(60))
    hint: Mapped[str] = mapped_column(String(8))
    permissions: Mapped[list[str]] = mapped_column(JSONB)
    all_books: Mapped[bool]
    book_ids: Mapped[list[str]] = mapped_column(JSONB)
    last_used_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class AiChange(Base):
    """One write request of a key. Written in the transaction of its first item."""

    __tablename__ = "ai_changes"
    __table_args__ = (
        UniqueConstraint("session_id", "request_id", name="uq_ai_change_request"),
        Index("ix_ai_changes_user", "user_id", "created_at"),
        Index("ix_ai_changes_created", "created_at"),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True)
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    session_id: Mapped[UUID] = mapped_column(ForeignKey("sessions.id"))
    request_id: Mapped[str] = mapped_column(String(64))
    request_hash: Mapped[str] = mapped_column(String(64))
    tool: Mapped[str] = mapped_column(String(32))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))


class AiChangeItem(Base):
    """One changed record. ``before`` is erased when undo is no longer offered."""

    __tablename__ = "ai_change_items"
    __table_args__ = (
        CheckConstraint("action IN ('create','update','delete')", name="ck_ai_change_action"),
        Index("ix_ai_change_items_entity", "entity_id"),
    )
    change_id: Mapped[UUID] = mapped_column(
        ForeignKey("ai_changes.id", ondelete="CASCADE"), primary_key=True
    )
    position: Mapped[int] = mapped_column(primary_key=True)
    scope_id: Mapped[UUID]
    entity_type: Mapped[str] = mapped_column(String(16))
    entity_id: Mapped[UUID]
    action: Mapped[str] = mapped_column(String(16))
    revision: Mapped[int] = mapped_column(BigInteger)
    # Hash of the content this change left behind; None after a deletion.
    after_hash: Mapped[str | None] = mapped_column(String(64))
    after_payer_hash: Mapped[str | None] = mapped_column(String(64))
    before: Mapped[dict | None] = mapped_column(JSONB(none_as_null=True))
    label: Mapped[dict] = mapped_column(JSONB)
    # A deleted record comes back under a new identifier.
    restored_id: Mapped[UUID | None]
    undone_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
