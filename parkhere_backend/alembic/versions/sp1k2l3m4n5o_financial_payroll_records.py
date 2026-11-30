"""add auditable payroll records to Finance Pro

Revision ID: sp1k2l3m4n5o
Revises: so0j1k2l3m4n
"""

from alembic import op
import sqlalchemy as sa


revision = "sp1k2l3m4n5o"
down_revision = "so0j1k2l3m4n"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column(
        "financial_entries",
        sa.Column("payroll_record_id", sa.String(length=36), nullable=True),
    )
    op.create_index(
        "ix_financial_entries_payroll_record_id",
        "financial_entries",
        ["payroll_record_id"],
        unique=True,
    )
    op.create_table(
        "financial_payroll_records",
        sa.Column("id", sa.CHAR(length=36), primary_key=True),
        sa.Column("tenant_id", sa.String(length=36), sa.ForeignKey("tenants.id"), nullable=False),
        sa.Column("employee_id", sa.String(length=36), sa.ForeignKey("users.id"), nullable=True),
        sa.Column("employee_name", sa.String(length=160), nullable=False),
        sa.Column("competence", sa.String(length=7), nullable=False),
        sa.Column("gross_amount", sa.Float(), nullable=False),
        sa.Column("discounts_amount", sa.Float(), nullable=False, server_default="0"),
        sa.Column("net_amount", sa.Float(), nullable=False),
        sa.Column("due_date", sa.DateTime(timezone=True), nullable=False),
        sa.Column("paid_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("status", sa.String(length=20), nullable=False, server_default="pending"),
        sa.Column("account_id", sa.String(length=36), sa.ForeignKey("financial_accounts.id"), nullable=False),
        sa.Column("cost_center_id", sa.String(length=36), sa.ForeignKey("financial_cost_centers.id"), nullable=True),
        sa.Column("service_type", sa.String(length=40), nullable=True),
        sa.Column("service_unit_id", sa.String(length=36), nullable=True),
        sa.Column("financial_entry_id", sa.String(length=36), sa.ForeignKey("financial_entries.id"), nullable=True, unique=True),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.create_index("ix_financial_payroll_records_tenant_id", "financial_payroll_records", ["tenant_id"])
    op.create_index("ix_financial_payroll_records_employee_id", "financial_payroll_records", ["employee_id"])
    op.create_index("ix_financial_payroll_records_competence", "financial_payroll_records", ["competence"])
    op.create_index("ix_financial_payroll_records_account_id", "financial_payroll_records", ["account_id"])
    op.create_index("ix_financial_payroll_records_cost_center_id", "financial_payroll_records", ["cost_center_id"])
    op.create_index("ix_financial_payroll_records_service_type", "financial_payroll_records", ["service_type"])
    op.create_index("ix_financial_payroll_records_service_unit_id", "financial_payroll_records", ["service_unit_id"])


def downgrade():
    for name in [
        "ix_financial_payroll_records_service_unit_id",
        "ix_financial_payroll_records_service_type",
        "ix_financial_payroll_records_cost_center_id",
        "ix_financial_payroll_records_account_id",
        "ix_financial_payroll_records_competence",
        "ix_financial_payroll_records_employee_id",
        "ix_financial_payroll_records_tenant_id",
    ]:
        op.drop_index(name, table_name="financial_payroll_records")
    op.drop_table("financial_payroll_records")
    op.drop_index("ix_financial_entries_payroll_record_id", table_name="financial_entries")
    op.drop_column("financial_entries", "payroll_record_id")
