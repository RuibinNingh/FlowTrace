"""What each AI key changed, with enough to undo it for a while."""

import sqlalchemy as sa
from alembic import op
from sqlalchemy.dialects import postgresql

revision = "0021_ai_changes"
down_revision = "0020_ai_keys"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "ai_changes",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("user_id", sa.Uuid(), nullable=False),
        sa.Column("session_id", sa.Uuid(), nullable=False),
        sa.Column("request_id", sa.String(length=64), nullable=False),
        sa.Column("request_hash", sa.String(length=64), nullable=False),
        sa.Column("tool", sa.String(length=32), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"]),
        sa.ForeignKeyConstraint(["session_id"], ["sessions.id"]),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("session_id", "request_id", name="uq_ai_change_request"),
    )
    op.create_index("ix_ai_changes_user", "ai_changes", ["user_id", "created_at"])
    op.create_index("ix_ai_changes_created", "ai_changes", ["created_at"])
    op.create_table(
        "ai_change_items",
        sa.Column("change_id", sa.Uuid(), nullable=False),
        sa.Column("position", sa.Integer(), nullable=False),
        sa.Column("scope_id", sa.Uuid(), nullable=False),
        sa.Column("entity_type", sa.String(length=16), nullable=False),
        sa.Column("entity_id", sa.Uuid(), nullable=False),
        sa.Column("action", sa.String(length=16), nullable=False),
        sa.Column("revision", sa.BigInteger(), nullable=False),
        sa.Column("after_hash", sa.String(length=64), nullable=True),
        sa.Column("before", postgresql.JSONB(astext_type=sa.Text()), nullable=True),
        sa.Column("label", postgresql.JSONB(astext_type=sa.Text()), nullable=False),
        sa.Column("restored_id", sa.Uuid(), nullable=True),
        sa.Column("undone_at", sa.DateTime(timezone=True), nullable=True),
        sa.CheckConstraint("action IN ('create','update','delete')", name="ck_ai_change_action"),
        sa.ForeignKeyConstraint(["change_id"], ["ai_changes.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("change_id", "position"),
    )
    op.create_index("ix_ai_change_items_entity", "ai_change_items", ["entity_id"])


def downgrade():
    op.drop_table("ai_change_items")
    op.drop_table("ai_changes")
