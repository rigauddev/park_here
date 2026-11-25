"""generalize convenience catalogs to service units

Revision ID: hi4j5k6l7m8n
Revises: hg3h4i5j6k7l
"""
from alembic import op
import sqlalchemy as sa


revision = "hi4j5k6l7m8n"
down_revision = "hg3h4i5j6k7l"
branch_labels = None
depends_on = None


def upgrade() -> None:
    for table in (
        "parking_convenience_products",
        "parking_convenience_settings",
        "parking_convenience_sales",
        "parking_convenience_orders",
    ):
        op.add_column(table, sa.Column("service_type", sa.String(40), nullable=False, server_default="parking"))
        op.add_column(table, sa.Column("service_unit_id", sa.String(36), nullable=True))
        op.create_index(f"ix_{table}_service_type", table, ["service_type"])
        op.create_index(f"ix_{table}_service_unit_id", table, ["service_unit_id"])

    for table in (
        "parking_convenience_products",
        "parking_convenience_settings",
        "parking_convenience_sales",
        "parking_convenience_orders",
    ):
        op.alter_column(table, "parking_id", existing_type=sa.String(36), nullable=True)

    # Keep legacy rows addressable through the new generic key.
    for table in (
        "parking_convenience_products",
        "parking_convenience_settings",
        "parking_convenience_sales",
        "parking_convenience_orders",
    ):
        op.execute(sa.text(f"UPDATE {table} SET service_unit_id = parking_id WHERE service_unit_id IS NULL"))


def downgrade() -> None:
    for table in (
        "parking_convenience_orders",
        "parking_convenience_sales",
        "parking_convenience_settings",
        "parking_convenience_products",
    ):
        op.drop_index(f"ix_{table}_service_unit_id", table_name=table)
        op.drop_index(f"ix_{table}_service_type", table_name=table)
        op.drop_column(table, "service_unit_id")
        op.drop_column(table, "service_type")
