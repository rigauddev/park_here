"""Link cost centers to any ServiceHub service unit."""
from alembic import op
import sqlalchemy as sa

revision = "qy4z5a6b7c8d"
down_revision = "qx3y4z5a6b7c"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("financial_cost_centers", sa.Column("service_type", sa.String(40), nullable=True))
    op.add_column("financial_cost_centers", sa.Column("service_unit_id", sa.String(36), nullable=True))
    op.create_index("ix_financial_cost_centers_service_type", "financial_cost_centers", ["service_type"])
    op.create_index("ix_financial_cost_centers_service_unit_id", "financial_cost_centers", ["service_unit_id"])


def downgrade():
    op.drop_index("ix_financial_cost_centers_service_unit_id", table_name="financial_cost_centers")
    op.drop_index("ix_financial_cost_centers_service_type", table_name="financial_cost_centers")
    op.drop_column("financial_cost_centers", "service_unit_id")
    op.drop_column("financial_cost_centers", "service_type")
