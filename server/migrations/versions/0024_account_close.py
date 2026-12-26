"""Let people close their own account and erase what was only theirs."""

from alembic import op

revision = "0024_account_close"
down_revision = "0023_favors"
branch_labels = None
depends_on = None

KINDS = (
    "'recurring_occurrence','installment_occurrence','import_preview','import_apply',"
    "'export','backup_create','backup_verify','restore_rehearsal','backup_quarantine',"
    "'book_leave'"
)
# Import receipts stay append-only, except when the account they belong to is closing.
RELEASE_GUARD = """
CREATE OR REPLACE FUNCTION public.flowtrace_import_source_release_immutable()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = pg_catalog
AS $guard$
BEGIN
    {allowance}
    RAISE EXCEPTION USING
        ERRCODE = '55000', MESSAGE = 'import_stage_source_release_immutable';
END;
$guard$;
"""
ALLOWANCE = """IF TG_OP = 'DELETE' THEN
        IF EXISTS (SELECT 1 FROM public.users
                   WHERE id = OLD.owner_user_id AND closing_at IS NOT NULL) THEN
            RETURN OLD;
        END IF;
    END IF;"""


def _job_kind(kinds):
    op.drop_constraint("ck_job_kind", "background_jobs", type_="check")
    op.create_check_constraint("ck_job_kind", "background_jobs", f"kind IN ({kinds})")


def upgrade():
    op.execute(
        """
        ALTER TABLE users ADD COLUMN closing_at timestamptz, ADD COLUMN closed_at timestamptz,
            ADD CONSTRAINT ck_user_closed CHECK (
                closed_at IS NULL OR (closing_at IS NOT NULL AND NOT enabled)
            )
        """
    )
    # A snapshot outlives the bill it was taken from.
    op.drop_constraint("departed_bills_bill_id_fkey", "departed_bills", type_="foreignkey")
    op.execute(RELEASE_GUARD.format(allowance=ALLOWANCE))
    _job_kind(KINDS + ",'account_close'")


def downgrade():
    op.execute(
        "DELETE FROM job_attempts WHERE job_id IN "
        "(SELECT id FROM background_jobs WHERE kind = 'account_close')"
    )
    op.execute(
        "UPDATE worker_states SET active_job_id = NULL WHERE active_job_id IN "
        "(SELECT id FROM background_jobs WHERE kind = 'account_close')"
    )
    op.execute("DELETE FROM background_jobs WHERE kind = 'account_close'")
    _job_kind(KINDS)
    op.execute(RELEASE_GUARD.format(allowance=""))
    op.execute(
        "ALTER TABLE departed_bills ADD CONSTRAINT departed_bills_bill_id_fkey "
        "FOREIGN KEY (bill_id) REFERENCES sync_entities(id) NOT VALID"
    )
    op.execute("ALTER TABLE users DROP COLUMN closed_at, DROP COLUMN closing_at")
