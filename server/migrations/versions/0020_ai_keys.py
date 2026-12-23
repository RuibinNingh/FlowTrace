"""Limits attached to the sessions of AI keys."""

import sqlalchemy as sa
from alembic import op
from sqlalchemy.dialects import postgresql

revision = "0020_ai_keys"
down_revision = "0019_import_source_history"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "ai_keys",
        sa.Column("session_id", sa.Uuid(), nullable=False),
        sa.Column("user_id", sa.Uuid(), nullable=False),
        sa.Column("name", sa.String(length=60), nullable=False),
        sa.Column("hint", sa.String(length=8), nullable=False),
        sa.Column("permissions", postgresql.JSONB(astext_type=sa.Text()), nullable=False),
        sa.Column("all_books", sa.Boolean(), nullable=False),
        sa.Column("book_ids", postgresql.JSONB(astext_type=sa.Text()), nullable=False),
        sa.Column("last_used_at", sa.DateTime(timezone=True), nullable=True),
        sa.CheckConstraint("jsonb_typeof(permissions)='array'", name="ck_ai_key_permissions"),
        sa.CheckConstraint(
            "jsonb_typeof(book_ids)='array' AND all_books = (jsonb_array_length(book_ids)=0)",
            name="ck_ai_key_books",
        ),
        sa.ForeignKeyConstraint(["session_id"], ["sessions.id"]),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"]),
        sa.PrimaryKeyConstraint("session_id"),
    )
    op.create_index(op.f("ix_ai_keys_user_id"), "ai_keys", ["user_id"])


def downgrade():
    # Without their limits the sessions must not survive as unrestricted ones.
    op.execute("UPDATE sessions SET revoked_at=now() WHERE purpose='mcp' AND revoked_at IS NULL")
    op.drop_index(op.f("ix_ai_keys_user_id"), table_name="ai_keys")
    op.drop_table("ai_keys")
