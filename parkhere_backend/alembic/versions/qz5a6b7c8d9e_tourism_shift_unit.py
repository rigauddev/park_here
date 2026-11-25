"""Attach operator shifts to tourism units."""
from alembic import op
import sqlalchemy as sa

revision = "qz5a6b7c8d9e"
down_revision = "qy4z5a6b7c8d"
branch_labels = None
depends_on = None

def upgrade():
    op.add_column("operator_work_shifts", sa.Column("tourism_unit_id", sa.String(36), nullable=True))
    op.create_index("ix_operator_work_shifts_tourism_unit_id", "operator_work_shifts", ["tourism_unit_id"])
    op.create_foreign_key("fk_operator_work_shifts_tourism_unit", "operator_work_shifts", "tourism_units", ["tourism_unit_id"], ["id"])

def downgrade():
    op.drop_constraint("fk_operator_work_shifts_tourism_unit", "operator_work_shifts", type_="foreignkey")
    op.drop_index("ix_operator_work_shifts_tourism_unit_id", table_name="operator_work_shifts")
    op.drop_column("operator_work_shifts", "tourism_unit_id")
