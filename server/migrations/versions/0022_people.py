"""Add profiles, people, membership requests, and revision-bound bill attribution."""

from alembic import op

revision = "0022_people"
down_revision = "0021_ai_changes"
branch_labels = None
depends_on = None


def upgrade():
    ddl = (
        """
        ALTER TABLE users ADD COLUMN display_name varchar(40),
            ADD COLUMN avatar_version varchar(16),
                ADD COLUMN profile_version bigint NOT NULL DEFAULT 1
        """,
        "ALTER TABLE books ADD COLUMN people_version bigint NOT NULL DEFAULT 1",
        "ALTER TABLE ai_change_items ADD COLUMN after_payer_hash varchar(64)",
        """
        ALTER TABLE book_memberships ADD COLUMN joined_at timestamptz,
            ADD COLUMN left_at timestamptz,
            ADD COLUMN left_name varchar(40), ADD COLUMN open_edits boolean NOT NULL DEFAULT false,
            ADD COLUMN proxy_consent varchar(4) NOT NULL DEFAULT 'none',
            ADD COLUMN proxy_until timestamptz,
            ADD CONSTRAINT ck_member_proxy CHECK (proxy_consent IN ('none','on','off'))
        """,
        """
        ALTER TABLE book_invites ADD COLUMN created_at timestamptz,
            ADD COLUMN approved_by uuid REFERENCES users(id), ADD COLUMN approved_at timestamptz
        """,
        """
        CREATE TABLE user_avatars (
            user_id uuid PRIMARY KEY REFERENCES users(id), content bytea NOT NULL,
            sha256 varchar(64) NOT NULL, size_bytes integer NOT NULL,
                updated_at timestamptz NOT NULL,
            CONSTRAINT ck_avatar_size
                CHECK (size_bytes BETWEEN 1 AND 65536 AND size_bytes = octet_length(content))
        )
        """,
        """
        CREATE TABLE book_requests (
            id uuid PRIMARY KEY, book_id uuid NOT NULL REFERENCES books(id),
            kind varchar(6) NOT NULL, invite_id uuid REFERENCES book_invites(id),
            subject_user_id uuid REFERENCES users(id),
                created_by uuid NOT NULL REFERENCES users(id),
            created_at timestamptz NOT NULL, expires_at timestamptz NOT NULL,
                state varchar(9) NOT NULL,
            decided_by uuid REFERENCES users(id), decided_at timestamptz,
            CONSTRAINT ck_book_request_subject CHECK (
                (kind = 'invite' AND invite_id IS NOT NULL AND subject_user_id IS NULL) OR
                (kind = 'remove' AND invite_id IS NULL AND subject_user_id IS NOT NULL)
            ),
            CONSTRAINT ck_book_request_state CHECK (state IN
                ('open','approved','declined','cancelled'))
        )
        """,
        """
        CREATE UNIQUE INDEX ix_book_requests_open_invite ON book_requests(invite_id)
        WHERE state = 'open' AND kind = 'invite'
        """,
        """
        CREATE UNIQUE INDEX ix_book_requests_open_remove ON book_requests(book_id, subject_user_id)
        WHERE state = 'open' AND kind = 'remove'
        """,
        """
        CREATE TABLE persons (
            id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES users(id),
                name varchar(40) NOT NULL,
            linked_user_id uuid REFERENCES users(id), archived_at timestamptz,
                created_at timestamptz NOT NULL,
            revision bigint NOT NULL
        )
        """,
        "CREATE INDEX ix_persons_user ON persons(user_id)",
        "CREATE TABLE person_state ("
        "user_id uuid PRIMARY KEY REFERENCES users(id), revision bigint NOT NULL)",
        """
        CREATE TABLE person_receipts (
            user_id uuid NOT NULL REFERENCES users(id), operation_id uuid NOT NULL,
            content_hash varchar(64) NOT NULL, result jsonb NOT NULL,
                created_at timestamptz NOT NULL,
            PRIMARY KEY (user_id, operation_id)
        )
        """,
        """
        ALTER TABLE sync_entities ADD COLUMN payer_kind varchar(7),
            ADD COLUMN payer_user_id uuid REFERENCES users(id),
            ADD COLUMN payer_person_id uuid REFERENCES persons(id),
            ADD COLUMN payer_confirmed boolean NOT NULL DEFAULT false,
            ADD COLUMN payer_set_at timestamptz,
                ADD COLUMN recorded_by_user_id uuid REFERENCES users(id),
            ADD COLUMN edited_by_user_id uuid REFERENCES users(id),
                ADD COLUMN edited_at timestamptz,
            ADD COLUMN money_edited_at timestamptz,
            ADD CONSTRAINT ck_bill_payer CHECK (
                CASE WHEN payer_kind = 'member' THEN payer_user_id IS NOT NULL AND
                    payer_person_id IS NULL
                     WHEN payer_kind = 'person' THEN payer_person_id IS NOT NULL AND
                         payer_user_id IS NULL
                     ELSE (payer_kind IS NULL OR payer_kind = 'unknown')
                          AND payer_user_id IS NULL AND payer_person_id IS NULL
                END
            )
        """,
        """
        CREATE INDEX ix_sync_entities_payer_person ON sync_entities(scope_id, payer_person_id)
        WHERE payer_person_id IS NOT NULL
        """,
        """
        CREATE TABLE book_departures (
            id uuid PRIMARY KEY, book_id uuid NOT NULL REFERENCES books(id),
                user_id uuid NOT NULL REFERENCES users(id),
            reason varchar(8) NOT NULL, mode varchar(6) NOT NULL,
                target_book_id uuid REFERENCES books(id),
            state varchar(7) NOT NULL, bill_count bigint NOT NULL, started_at timestamptz NOT NULL,
            finished_at timestamptz,
            CONSTRAINT ck_book_departure_reason CHECK (reason IN ('left','removed','closed')),
            CONSTRAINT ck_book_departure_mode CHECK (mode IN ('return','wipe')),
            CONSTRAINT ck_book_departure_state CHECK (state IN ('running','done'))
        )
        """,
        """
        CREATE UNIQUE INDEX ix_book_departures_running ON book_departures(book_id, user_id)
        WHERE state = 'running'
        """,
        """
        CREATE TABLE departed_bills (
            id uuid PRIMARY KEY,
                departure_id uuid NOT NULL REFERENCES book_departures(id) ON DELETE CASCADE,
            book_id uuid NOT NULL REFERENCES books(id),
                bill_id uuid NOT NULL REFERENCES sync_entities(id),
            business_date date NOT NULL, position bigint NOT NULL,
            data jsonb NOT NULL, person_name varchar(40),
            CONSTRAINT uq_departed_bill_book UNIQUE (book_id, bill_id),
            CONSTRAINT ck_departed_bill_size CHECK (octet_length(data::text) <= 8192)
        )
        """,
        "CREATE INDEX ix_departed_bills_departure_page ON departed_bills(departure_id, position)",
    )
    for statement in ddl:
        op.execute(statement)
    _job_kind(include_leave=True)
    _backfill()


def _job_kind(*, include_leave):
    kinds = (
        "'recurring_occurrence','installment_occurrence','import_preview','import_apply',"
        "'export','backup_create','backup_verify','restore_rehearsal','backup_quarantine'"
    )
    if include_leave:
        kinds += ",'book_leave'"
    op.drop_constraint("ck_job_kind", "background_jobs", type_="check")
    op.create_check_constraint("ck_job_kind", "background_jobs", f"kind IN ({kinds})")


def _backfill():
    context = op.get_context()
    counts = {}

    def apply(key, statement):
        if context.as_sql:
            op.execute(statement)
        else:
            counts[key] = op.get_bind().exec_driver_sql(statement).rowcount

    apply(
        "recorded_from_push",
        """
        WITH receipts AS (
            SELECT DISTINCT ON (result->>'entity_id')
                (result->>'entity_id')::uuid AS entity_id, user_id
            FROM sync_receipts
            WHERE status = 'applied' AND result->>'revision' = '1' AND result ? 'entity_id'
            ORDER BY result->>'entity_id', created_at, operation_id
        )
        UPDATE sync_entities e SET recorded_by_user_id = r.user_id FROM receipts r
        WHERE e.id = r.entity_id AND e.entity_type = 'bill'
        """,
    )
    apply(
        "recorded_from_import",
        """
        UPDATE sync_entities e SET recorded_by_user_id = i.user_id FROM import_items i
        WHERE i.entity_id = e.id AND e.entity_type = 'bill' AND e.recorded_by_user_id IS NULL
        """,
    )
    apply(
        "payer_from_account",
        """
        WITH owners AS (
            SELECT e.id, min(s.owner_user_id::text)::uuid AS owner
            FROM sync_entities e
            JOIN sync_entities a ON a.id IN (
                (e.payload->>'account_id')::uuid, (e.payload->>'from_account_id')::uuid,
                (e.payload->>'to_account_id')::uuid, (e.payload#>>'{fee,account_id}')::uuid
            ) AND a.entity_type = 'account'
            JOIN sync_scopes s ON s.id = a.scope_id AND s.kind = 'user'
            WHERE e.entity_type = 'bill' AND e.payload->>'bill_type' IN (
                'expense','income','refund','reimbursement'
            )
            GROUP BY e.id HAVING count(DISTINCT s.owner_user_id) = 1
        )
        UPDATE sync_entities e
        SET payer_kind = 'member', payer_user_id = o.owner, payer_confirmed = true,
            payer_set_at = e.created_at
        FROM owners o WHERE e.id = o.id
        """,
    )
    apply(
        "payer_before_sharing",
        """
        WITH history AS (
            SELECT book_id, count(*) AS member_count FROM book_memberships GROUP BY book_id
        ), first_join AS (
            SELECT target_id AS book_id, min(created_at) AS joined_at FROM admin_audit
            WHERE action = 'book.join' GROUP BY target_id
        )
        UPDATE sync_entities e SET payer_kind = 'member',
            payer_user_id = coalesce(e.recorded_by_user_id, b.owner_user_id),
            payer_confirmed = true, payer_set_at = e.created_at
        FROM books b LEFT JOIN history h ON h.book_id = b.id
            LEFT JOIN first_join j ON j.book_id = b.id
        WHERE e.scope_id = b.id AND e.entity_type = 'bill' AND e.payer_kind IS NULL
            AND e.payload->>'bill_type' IN ('expense','income','refund','reimbursement')
            AND ((h.member_count = 1 AND j.joined_at IS NULL) OR e.created_at < j.joined_at)
        """,
    )
    apply(
        "edited_from_push",
        """
        WITH receipts AS (
            SELECT DISTINCT ON (result->>'entity_id')
                (result->>'entity_id')::uuid AS entity_id, user_id, created_at
            FROM sync_receipts
            WHERE status = 'applied' AND result ? 'entity_id'
                AND (result->>'revision')::bigint > 1
            ORDER BY result->>'entity_id', (result->>'revision')::bigint DESC,
                created_at DESC, operation_id
        )
        UPDATE sync_entities e SET edited_by_user_id = r.user_id, edited_at = r.created_at
        FROM receipts r WHERE e.id = r.entity_id AND e.entity_type = 'bill'
        """,
    )
    apply(
        "books_checked",
        """
        UPDATE books b SET shared = (
            SELECT count(*) > 1 FROM book_memberships m WHERE m.book_id = b.id AND m.active
        )
        """,
    )
    apply(
        "joined_from_audit",
        """
        WITH joins AS (
            SELECT target_id, actor_id, max(created_at) AS joined_at
            FROM admin_audit WHERE action = 'book.join' GROUP BY target_id, actor_id
        )
        UPDATE book_memberships m SET joined_at = j.joined_at FROM joins j
        WHERE j.target_id = m.book_id AND j.actor_id = m.user_id
        """,
    )
    if not context.as_sql:
        summary = (
            op.get_bind()
            .exec_driver_sql(
                """
            SELECT count(*) FILTER (WHERE e.entity_type = 'bill') AS bills,
                   count(*) FILTER (WHERE e.entity_type = 'bill'
                                    AND e.recorded_by_user_id IS NULL) AS recorder_unknown,
                   count(*) FILTER (WHERE e.entity_type = 'bill' AND e.payer_kind IS NULL
                                    AND e.payload->>'bill_type' IN
                                        ('expense','income','refund','reimbursement'))
                       AS payer_unknown,
                   count(*) FILTER (WHERE e.entity_type = 'account' AND NOT e.deleted
                                    AND s.kind = 'book') AS book_accounts,
                   (SELECT count(*) FROM books WHERE shared AND NOT deleted) AS shared_books,
                   (SELECT count(*) FROM book_memberships WHERE NOT active) AS former_memberships
            FROM sync_entities e JOIN sync_scopes s ON s.id = e.scope_id
            """
            )
            .mappings()
            .one()
        )
        context.config.attributes["people_backfill"] = counts | dict(summary)


def downgrade():
    op.drop_column("ai_change_items", "after_payer_hash")
    op.execute(
        "UPDATE worker_states SET active_job_id = NULL WHERE active_job_id IN "
        "(SELECT id FROM background_jobs WHERE kind = 'book_leave')"
    )
    op.execute(
        "DELETE FROM job_attempts WHERE job_id IN "
        "(SELECT id FROM background_jobs WHERE kind = 'book_leave')"
    )
    op.execute("DELETE FROM background_jobs WHERE kind = 'book_leave'")
    _job_kind(include_leave=False)
    op.execute(
        """
        ALTER TABLE sync_entities DROP COLUMN payer_kind, DROP COLUMN payer_user_id,
            DROP COLUMN payer_person_id, DROP COLUMN payer_confirmed, DROP COLUMN payer_set_at,
            DROP COLUMN recorded_by_user_id, DROP COLUMN edited_by_user_id, DROP COLUMN edited_at,
            DROP COLUMN money_edited_at
        """
    )
    for name in (
        "departed_bills",
        "book_departures",
        "book_requests",
        "person_receipts",
        "person_state",
        "persons",
        "user_avatars",
    ):
        op.drop_table(name)
    op.execute(
        "ALTER TABLE book_invites DROP COLUMN created_at, "
        "DROP COLUMN approved_by, DROP COLUMN approved_at"
    )
    op.execute(
        """
        ALTER TABLE book_memberships DROP COLUMN joined_at, DROP COLUMN left_at,
            DROP COLUMN left_name,
            DROP COLUMN open_edits, DROP COLUMN proxy_consent, DROP COLUMN proxy_until
        """
    )
    op.drop_column("books", "people_version")
    for column in ("display_name", "avatar_version", "profile_version"):
        op.drop_column("users", column)
