"""store optional table and reservation context on convenience tabs

Revision ID: az2c3d4e5f6g
Revises: aq1b2c3d4e5f
"""
from alembic import op
import sqlalchemy as sa

revision = "az2c3d4e5f6g"
down_revision = "aq1b2c3d4e5f"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("parking_convenience_orders", sa.Column("table_name", sa.String(80), nullable=True))
    op.add_column("parking_convenience_orders", sa.Column("reservation_id", sa.String(36), nullable=True))
    op.create_index("ix_parking_convenience_orders_reservation_id", "parking_convenience_orders", ["reservation_id"])


def downgrade() -> None:
    op.drop_index("ix_parking_convenience_orders_reservation_id", table_name="parking_convenience_orders")
    op.drop_column("parking_convenience_orders", "reservation_id")
    op.drop_column("parking_convenience_orders", "table_name")
