"""Retain source provenance for each import after an earlier batch is undone."""

from alembic import op

revision = "0019_import_source_history"
down_revision = "0018_import_file_name"
branch_labels = None
depends_on = None


def upgrade():
    op.drop_constraint("import_items_pkey", "import_items", type_="primary")
    op.create_primary_key(
        "import_items_pkey",
        "import_items",
        ["user_id", "source_namespace", "source_id", "batch_id"],
    )


def downgrade():
    raise RuntimeError("Reimported sources may have multiple historical items; restore a backup")
