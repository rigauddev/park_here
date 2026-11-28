"""configure rental reservation fee mode

Revision ID: sj5f6g7h8i9j
Revises: si4e5f6g7h8i
"""

from alembic import op
import sqlalchemy as sa


revision = "sj5f6g7h8i9j"
down_revision = "si4e5f6g7h8i"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column(
        "rental_plans",
        sa.Column("reservation_fee_mode", sa.String(length=16), nullable=False, server_default="percentage"),
    )
    op.add_column(
        "rental_plans",
        sa.Column("reservation_fee_value", sa.Float(), nullable=False, server_default="0"),
    )


def downgrade():
    op.drop_column("rental_plans", "reservation_fee_value")
    op.drop_column("rental_plans", "reservation_fee_mode")
