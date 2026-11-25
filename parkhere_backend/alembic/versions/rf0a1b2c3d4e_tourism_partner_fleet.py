"""Allow tourism fleet assets owned by the agency or partner operated.

Revision ID: rf0a1b2c3d4e
Revises: re9f0a1b2c3d
"""

from alembic import op
import sqlalchemy as sa


revision = "rf0a1b2c3d4e"
down_revision = "re9f0a1b2c3d"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("tourism_fleet", sa.Column("ownership_type", sa.String(20), nullable=False, server_default="owned"))
    op.add_column("tourism_fleet", sa.Column("partner_name", sa.String(160), nullable=True))
    op.add_column("tourism_fleet", sa.Column("partner_contact", sa.String(40), nullable=True))
    op.add_column("tourism_offers", sa.Column("fleet_ids", sa.Text(), nullable=True))


def downgrade():
    op.drop_column("tourism_offers", "fleet_ids")
    op.drop_column("tourism_fleet", "partner_contact")
    op.drop_column("tourism_fleet", "partner_name")
    op.drop_column("tourism_fleet", "ownership_type")
