"""Add soft-delete timestamps required by the shared BaseModel to HR tables."""
from alembic import op
import sqlalchemy as sa

revision = "hx6v7w8x9y0z"
down_revision = "hw5u6v7w8x9y"
branch_labels = None
depends_on = None


def upgrade():
    # The HR tables were introduced before BaseModel's deleted_at column was
    # added.  Keep the migration additive so existing homologation data is
    # preserved while ORM selects remain compatible with BaseModel.
    for table in ("partner_vacation_plans", "partner_attendance_records"):
        op.add_column(table, sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True))


def downgrade():
    for table in ("partner_attendance_records", "partner_vacation_plans"):
        op.drop_column(table, "deleted_at")
