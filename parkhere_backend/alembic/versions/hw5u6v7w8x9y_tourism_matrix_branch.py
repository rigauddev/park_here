"""Add matrix/branch metadata to tourism service units."""
from alembic import op
import sqlalchemy as sa

revision = "hw5u6v7w8x9y"
down_revision = "hv4t5u6v7w8x"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("tourism_units", sa.Column("parent_unit_id", sa.String(36), nullable=True))
    op.add_column("tourism_units", sa.Column("unit_kind", sa.String(20), nullable=False, server_default="branch"))
    op.create_index("ix_tourism_units_parent_unit_id", "tourism_units", ["parent_unit_id"])


def downgrade():
    op.drop_index("ix_tourism_units_parent_unit_id", table_name="tourism_units")
    op.drop_column("tourism_units", "unit_kind")
    op.drop_column("tourism_units", "parent_unit_id")
