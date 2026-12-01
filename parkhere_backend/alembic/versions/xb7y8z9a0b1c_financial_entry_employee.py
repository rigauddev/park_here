"""link manual financial entries to an employee

Revision ID: xb7y8z9a0b1c
Revises: xa6y7z8a9b0c
"""
from alembic import op
import sqlalchemy as sa

revision = "xb7y8z9a0b1c"
down_revision = "xa6y7z8a9b0c"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column(
        "financial_entries",
        sa.Column("employee_id", sa.String(length=36), nullable=True),
    )
    op.add_column(
        "financial_entries",
        sa.Column("employee_name", sa.String(length=160), nullable=True),
    )
    op.create_index(
        "ix_financial_entries_employee_id",
        "financial_entries",
        ["employee_id"],
    )
    op.create_foreign_key(
        "fk_financial_entries_employee_id_users",
        "financial_entries",
        "users",
        ["employee_id"],
        ["id"],
    )


def downgrade():
    op.drop_constraint(
        "fk_financial_entries_employee_id_users",
        "financial_entries",
        type_="foreignkey",
    )
    op.drop_index("ix_financial_entries_employee_id", table_name="financial_entries")
    op.drop_column("financial_entries", "employee_name")
    op.drop_column("financial_entries", "employee_id")
