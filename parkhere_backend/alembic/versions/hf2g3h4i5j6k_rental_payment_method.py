"""store rental reservation payment method

Revision ID: hf2g3h4i5j6k
Revises: he1f2g3h4i5j
"""
from alembic import op
import sqlalchemy as sa

revision = "hf2g3h4i5j6k"
down_revision = "he1f2g3h4i5j"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("rental_reservations", sa.Column("payment_method", sa.String(30), nullable=True))


def downgrade() -> None:
    op.drop_column("rental_reservations", "payment_method")
