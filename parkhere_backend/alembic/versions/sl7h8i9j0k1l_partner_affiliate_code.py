"""add partner affiliate code

Revision ID: sl7h8i9j0k1l
Revises: sk6g7h8i9j0k
"""

from alembic import op
import sqlalchemy as sa


revision = "sl7h8i9j0k1l"
down_revision = "sk6g7h8i9j0k"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("partner_profiles", sa.Column("affiliate_code", sa.String(length=40), nullable=True))
    op.create_index("ix_partner_profiles_affiliate_code", "partner_profiles", ["affiliate_code"], unique=True)


def downgrade():
    op.drop_index("ix_partner_profiles_affiliate_code", table_name="partner_profiles")
    op.drop_column("partner_profiles", "affiliate_code")
