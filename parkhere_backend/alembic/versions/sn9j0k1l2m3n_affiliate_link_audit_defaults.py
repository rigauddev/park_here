"""add audit defaults to affiliate links

Revision ID: sn9j0k1l2m3n
Revises: sm8i9j0k1l2m
"""

from alembic import op
import sqlalchemy as sa


revision = "sn9j0k1l2m3n"
down_revision = "sm8i9j0k1l2m"
branch_labels = None
depends_on = None


def upgrade():
    op.alter_column(
        "affiliate_service_links",
        "created_at",
        existing_type=sa.DateTime(timezone=True),
        server_default=sa.text("CURRENT_TIMESTAMP"),
    )
    op.alter_column(
        "affiliate_service_links",
        "updated_at",
        existing_type=sa.DateTime(timezone=True),
        server_default=sa.text("CURRENT_TIMESTAMP"),
    )


def downgrade():
    op.alter_column("affiliate_service_links", "updated_at", existing_type=sa.DateTime(timezone=True), server_default=None)
    op.alter_column("affiliate_service_links", "created_at", existing_type=sa.DateTime(timezone=True), server_default=None)
