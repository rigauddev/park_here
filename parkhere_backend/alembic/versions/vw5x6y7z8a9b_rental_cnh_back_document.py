"""store the back image of a rental customer CNH

Revision ID: vw5x6y7z8a9b
Revises: uv4w5x6y7z8a
"""

from alembic import op
import sqlalchemy as sa


revision = "vw5x6y7z8a9b"
down_revision = "uv4w5x6y7z8a"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column(
        "rental_customer_profiles",
        sa.Column("cnh_back_document_path", sa.String(length=500), nullable=True),
    )


def downgrade():
    op.drop_column("rental_customer_profiles", "cnh_back_document_path")
