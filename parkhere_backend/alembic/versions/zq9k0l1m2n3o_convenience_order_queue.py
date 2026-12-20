"""add operational queue states for convenience orders and items"""
from alembic import op
import sqlalchemy as sa

revision = "zq9k0l1m2n3o"
down_revision = "bc3d4e5f6g7h"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("parking_convenience_orders", sa.Column("fulfillment_status", sa.String(20), nullable=False, server_default="new"))
    op.add_column("parking_convenience_orders", sa.Column("fulfillment_rejection_reason", sa.String(240), nullable=True))
    op.create_index("ix_parking_convenience_orders_fulfillment_status", "parking_convenience_orders", ["fulfillment_status"])
    op.add_column("parking_convenience_order_items", sa.Column("fulfillment_status", sa.String(20), nullable=False, server_default="new"))


def downgrade():
    op.drop_column("parking_convenience_order_items", "fulfillment_status")
    op.drop_index("ix_parking_convenience_orders_fulfillment_status", table_name="parking_convenience_orders")
    op.drop_column("parking_convenience_orders", "fulfillment_rejection_reason")
    op.drop_column("parking_convenience_orders", "fulfillment_status")
