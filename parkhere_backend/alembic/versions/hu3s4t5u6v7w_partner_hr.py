"""Add partner HR vacation and attendance records."""
from alembic import op
import sqlalchemy as sa

revision = "hu3s4t5u6v7w"
down_revision = "ht2r3s4t5u6v"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "partner_vacation_plans",
        sa.Column("tenant_id", sa.String(36), nullable=False),
        sa.Column("operator_id", sa.String(36), nullable=False),
        sa.Column("start_date", sa.Date(), nullable=False),
        sa.Column("end_date", sa.Date(), nullable=False),
        sa.Column("status", sa.String(20), nullable=False, server_default="planned"),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("created_by", sa.String(36), nullable=False),
        sa.Column("id", sa.String(36), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["tenant_id"], ["tenants.id"]),
        sa.ForeignKeyConstraint(["operator_id"], ["users.id"]),
        sa.ForeignKeyConstraint(["created_by"], ["users.id"]),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_partner_vacation_plans_tenant_id", "partner_vacation_plans", ["tenant_id"])
    op.create_index("ix_partner_vacation_plans_operator_id", "partner_vacation_plans", ["operator_id"])
    op.create_table(
        "partner_attendance_records",
        sa.Column("tenant_id", sa.String(36), nullable=False),
        sa.Column("operator_id", sa.String(36), nullable=False),
        sa.Column("service_type", sa.String(40), nullable=False, server_default="parking"),
        sa.Column("service_unit_id", sa.String(36), nullable=True),
        sa.Column("action", sa.String(20), nullable=False, server_default="checkin"),
        sa.Column("occurred_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("latitude", sa.Float(), nullable=True),
        sa.Column("longitude", sa.Float(), nullable=True),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("id", sa.String(36), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["tenant_id"], ["tenants.id"]),
        sa.ForeignKeyConstraint(["operator_id"], ["users.id"]),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_partner_attendance_records_tenant_id", "partner_attendance_records", ["tenant_id"])
    op.create_index("ix_partner_attendance_records_operator_id", "partner_attendance_records", ["operator_id"])
    op.create_index("ix_partner_attendance_records_service_unit_id", "partner_attendance_records", ["service_unit_id"])


def downgrade():
    op.drop_table("partner_attendance_records")
    op.drop_table("partner_vacation_plans")
