"""Link financial entries to any service unit, not only parking."""
from alembic import op
import sqlalchemy as sa

revision = "hy7w8x9y0z1a"
down_revision = "hx6v7w8x9y0z"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("financial_entries", sa.Column("service_type", sa.String(40), nullable=True))
    op.add_column("financial_entries", sa.Column("service_unit_id", sa.String(36), nullable=True))
    op.create_index("ix_financial_entries_service_type", "financial_entries", ["service_type"])
    op.create_index("ix_financial_entries_service_unit_id", "financial_entries", ["service_unit_id"])


def downgrade():
    op.drop_index("ix_financial_entries_service_unit_id", table_name="financial_entries")
    op.drop_index("ix_financial_entries_service_type", table_name="financial_entries")
    op.drop_column("financial_entries", "service_unit_id")
    op.drop_column("financial_entries", "service_type")
