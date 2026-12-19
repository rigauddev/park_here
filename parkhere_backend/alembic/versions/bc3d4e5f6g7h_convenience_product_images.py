"""add optional product image URL for catalog/menu cards

Revision ID: bc3d4e5f6g7h
Revises: az2c3d4e5f6g
"""
from alembic import op
import sqlalchemy as sa

revision = "bc3d4e5f6g7h"
down_revision = "az2c3d4e5f6g"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("parking_convenience_products", sa.Column("image_url", sa.String(500), nullable=True))


def downgrade() -> None:
    op.drop_column("parking_convenience_products", "image_url")
