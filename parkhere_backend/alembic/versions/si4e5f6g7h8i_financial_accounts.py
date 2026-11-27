"""add financial accounts and link ledger entries

Revision ID: si4e5f6g7h8i
Revises: sh3d4e5f6g7h
"""

from alembic import op
import sqlalchemy as sa


revision = "si4e5f6g7h8i"
down_revision = "sh3d4e5f6g7h"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "financial_accounts",
        sa.Column("id", sa.CHAR(length=36), primary_key=True),
        sa.Column("tenant_id", sa.String(length=36), sa.ForeignKey("tenants.id"), nullable=False),
        sa.Column("service_type", sa.String(length=40), nullable=True),
        sa.Column("service_unit_id", sa.String(length=36), nullable=True),
        sa.Column("name", sa.String(length=120), nullable=False),
        sa.Column("account_type", sa.String(length=30), nullable=False, server_default="bank"),
        sa.Column("opening_balance", sa.Float(), nullable=False, server_default="0"),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.create_index("ix_financial_accounts_tenant_id", "financial_accounts", ["tenant_id"])
    op.create_index("ix_financial_accounts_service_type", "financial_accounts", ["service_type"])
    op.create_index("ix_financial_accounts_service_unit_id", "financial_accounts", ["service_unit_id"])
    op.add_column("financial_entries", sa.Column("account_id", sa.String(length=36), nullable=True))
    op.create_foreign_key(
        "fk_financial_entries_account_id",
        "financial_entries",
        "financial_accounts",
        ["account_id"],
        ["id"],
    )
    op.create_index("ix_financial_entries_account_id", "financial_entries", ["account_id"])


def downgrade():
    op.drop_index("ix_financial_entries_account_id", table_name="financial_entries")
    op.drop_constraint("fk_financial_entries_account_id", "financial_entries", type_="foreignkey")
    op.drop_column("financial_entries", "account_id")
    op.drop_index("ix_financial_accounts_service_unit_id", table_name="financial_accounts")
    op.drop_index("ix_financial_accounts_service_type", table_name="financial_accounts")
    op.drop_index("ix_financial_accounts_tenant_id", table_name="financial_accounts")
    op.drop_table("financial_accounts")
