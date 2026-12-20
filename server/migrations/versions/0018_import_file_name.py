"""Store an optional private basename for the owner's cross-device history."""

import sqlalchemy as sa
from alembic import op

revision = "0018_import_file_name"
down_revision = "0017_import_stats"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("import_stages", sa.Column("file_name", sa.String(255), nullable=True))


def downgrade():
    op.drop_column("import_stages", "file_name")
