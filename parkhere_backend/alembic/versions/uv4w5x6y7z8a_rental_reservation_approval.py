"""add rental reservation approval workflow

Revision ID: uv4w5x6y7z8a
Revises: sq2r3s4t5u6v
"""

from alembic import op
import sqlalchemy as sa


revision = "uv4w5x6y7z8a"
down_revision = "sq2r3s4t5u6v"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column(
        "rental_reservations",
        sa.Column(
            "approval_status",
            sa.String(length=24),
            nullable=False,
            server_default="approved",
        ),
    )
    op.add_column(
        "rental_reservations",
        sa.Column(
            "approval_mode_snapshot",
            sa.String(length=24),
            nullable=False,
            server_default="automatic",
        ),
    )


def downgrade():
    op.drop_column("rental_reservations", "approval_mode_snapshot")
    op.drop_column("rental_reservations", "approval_status")
