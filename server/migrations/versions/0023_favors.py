"""Add private favours and one-use links that match a person with an account."""

from alembic import op

revision = "0023_favors"
down_revision = "0022_people"
branch_labels = None
depends_on = None


def upgrade():
    for statement in (
        """
        CREATE TABLE favors (
            id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES users(id),
            person_id uuid NOT NULL REFERENCES persons(id) ON DELETE CASCADE,
            direction varchar(11) NOT NULL, what varchar(200) NOT NULL, day date NOT NULL,
            amount_minor bigint, currency varchar(3), currency_scale smallint,
            bill_id uuid REFERENCES sync_entities(id) ON DELETE SET NULL,
            created_at timestamptz NOT NULL, revision bigint NOT NULL,
            deleted boolean NOT NULL DEFAULT false,
            CONSTRAINT ck_favor_direction CHECK (direction IN ('they_helped','i_helped')),
            CONSTRAINT ck_favor_amount CHECK (
                (amount_minor IS NULL AND currency IS NULL AND currency_scale IS NULL) OR
                (amount_minor > 0 AND currency IS NOT NULL AND currency_scale IS NOT NULL)
            ),
            CONSTRAINT ck_favor_what CHECK (deleted = (what = ''))
        )
        """,
        "CREATE INDEX ix_favors_user_revision ON favors(user_id, revision)",
        "CREATE INDEX ix_favors_person ON favors(person_id)",
        "CREATE INDEX ix_favors_bill ON favors(bill_id) WHERE bill_id IS NOT NULL",
        """
        CREATE TABLE person_links (
            id uuid PRIMARY KEY,
            person_id uuid NOT NULL REFERENCES persons(id) ON DELETE CASCADE,
            token_hash varchar(64) NOT NULL UNIQUE,
            created_at timestamptz NOT NULL, expires_at timestamptz NOT NULL,
            used_by uuid REFERENCES users(id), used_at timestamptz, revoked_at timestamptz,
            CONSTRAINT ck_person_link_used CHECK ((used_by IS NULL) = (used_at IS NULL))
        )
        """,
        """
        CREATE UNIQUE INDEX ix_person_links_live ON person_links(person_id)
        WHERE revoked_at IS NULL
        """,
        "CREATE INDEX ix_person_links_used ON person_links(used_by) WHERE revoked_at IS NULL",
    ):
        op.execute(statement)


def downgrade():
    op.execute("DROP TABLE person_links")
    op.execute("DROP TABLE favors")
