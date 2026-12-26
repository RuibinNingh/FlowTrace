"""Remember what changed in a shared book, and who changed it."""

from alembic import op

revision = "0025_activities"
down_revision = "0024_account_close"
branch_labels = None
depends_on = None


def upgrade():
    op.execute(
        """
        CREATE TABLE book_activities (
            book_id uuid NOT NULL REFERENCES books(id), seq bigint NOT NULL,
            created_at timestamptz NOT NULL, actor_id uuid REFERENCES users(id),
            kind varchar(24) NOT NULL, entity_id uuid, data jsonb NOT NULL,
            PRIMARY KEY (book_id, seq),
            CONSTRAINT ck_book_activity_seq CHECK (seq > 0),
            CONSTRAINT ck_book_activity_size CHECK (octet_length(data::text) <= 4096)
        )
        """
    )
    op.execute(
        "CREATE INDEX ix_book_activities_entity ON book_activities(book_id, entity_id) "
        "WHERE entity_id IS NOT NULL"
    )


def downgrade():
    op.execute("DROP TABLE book_activities")
