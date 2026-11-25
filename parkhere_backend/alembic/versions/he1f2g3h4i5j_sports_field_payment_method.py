"""store sports reservation payment method

Revision ID: he1f2g3h4i5j
Revises: hd0e1f2g3h4i
"""
from alembic import op
import sqlalchemy as sa

revision = "he1f2g3h4i5j"
down_revision = "hd0e1f2g3h4i"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        "sports_field_reservations",
        sa.Column("payment_method", sa.String(30), nullable=True),
    )


def downgrade() -> None:
    op.drop_column("sports_field_reservations", "payment_method")
