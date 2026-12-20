"""Store optional, non-authoritative import reference counts and exact totals."""

import sqlalchemy as sa
from alembic import op
from sqlalchemy.dialects.postgresql import JSONB

revision = "0017_import_stats"
down_revision = "0016_backup_quarantine"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("import_stage_requirements", sa.Column("stats", JSONB, nullable=True))
    op.create_check_constraint(
        "ck_stage_requirement_stats",
        "import_stage_requirements",
        "stats IS NULL OR jsonb_typeof(stats)='object'",
    )


def downgrade():
    op.drop_constraint("ck_stage_requirement_stats", "import_stage_requirements", type_="check")
    op.drop_column("import_stage_requirements", "stats")
