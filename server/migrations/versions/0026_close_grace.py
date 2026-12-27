"""A revocable request precedes the existing irreversible closure workflow."""

from alembic import op

revision = "0026_close_grace"
down_revision = "0025_activities"
branch_labels = None
depends_on = None


def upgrade():
    op.execute(
        """
        ALTER TABLE users ADD COLUMN close_due_at timestamptz, ADD COLUMN close_request_id uuid,
            ADD CONSTRAINT ck_close_grace CHECK (
                (close_request_id IS NULL AND close_due_at IS NULL) OR
                (close_request_id IS NOT NULL AND close_due_at IS NOT NULL AND
                 closing_at IS NOT NULL AND closed_at IS NULL AND enabled AND
                 close_due_at = closing_at + interval '720 hours')
            )
        """
    )


def downgrade():
    # An older worker could treat a pending request as irreversible.
    op.execute(
        """
        DO $$ BEGIN
            IF EXISTS (SELECT 1 FROM users WHERE close_request_id IS NOT NULL) THEN
                RAISE EXCEPTION 'pending_closures_prevent_downgrade';
            END IF;
        END $$;
        """
    )
    op.execute("ALTER TABLE users DROP COLUMN close_request_id, DROP COLUMN close_due_at")
