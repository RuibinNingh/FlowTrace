from datetime import datetime
from uuid import UUID

from sqlalchemy import CheckConstraint, DateTime, ForeignKey, String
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
