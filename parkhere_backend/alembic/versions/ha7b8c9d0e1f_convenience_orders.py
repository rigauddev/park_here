"""add convenience customer tabs

Revision ID: ha7b8c9d0e1f
Revises: gz6a7b8c9d0e
"""

from alembic import op
import sqlalchemy as sa


revision = "ha7b8c9d0e1f"
down_revision = "gz6a7b8c9d0e"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "parking_convenience_orders",
        sa.Column("tenant_id", sa.String(length=36), nullable=False),
        sa.Column("parking_id", sa.String(length=36), nullable=False),
        sa.Column("operator_id", sa.String(length=36), nullable=False),
        sa.Column("customer_user_id", sa.String(length=36), nullable=True),
        sa.Column("customer_name", sa.String(length=160), nullable=True),
        sa.Column("customer_cpf", sa.String(length=14), nullable=True),
        sa.Column("customer_phone", sa.String(length=30), nullable=True),
        sa.Column("status", sa.String(length=20), nullable=False, server_default="open"),
        sa.Column("payment_method", sa.String(length=20), nullable=True),
        sa.Column("subtotal", sa.Float(), nullable=False, server_default="0"),
        sa.Column("cover_amount", sa.Float(), nullable=False, server_default="0"),
        sa.Column("waiter_service_amount", sa.Float(), nullable=False, server_default="0"),
        sa.Column("total_amount", sa.Float(), nullable=False, server_default="0"),
        sa.Column("cash_received", sa.Float(), nullable=True),
        sa.Column("change_amount", sa.Float(), nullable=False, server_default="0"),
        sa.Column("paid_at", sa.DateTime(), nullable=True),
        sa.Column("id", sa.CHAR(length=36), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
        sa.ForeignKeyConstraint(["tenant_id"], ["tenants.id"]),
        sa.ForeignKeyConstraint(["parking_id"], ["parkings.id"]),
        sa.ForeignKeyConstraint(["operator_id"], ["users.id"]),
        sa.ForeignKeyConstraint(["customer_user_id"], ["users.id"]),
        sa.PrimaryKeyConstraint("id"),
    )
    for name, column in (
        ("ix_parking_convenience_orders_tenant_id", "tenant_id"),
        ("ix_parking_convenience_orders_parking_id", "parking_id"),
        ("ix_parking_convenience_orders_customer_user_id", "customer_user_id"),
        ("ix_parking_convenience_orders_customer_cpf", "customer_cpf"),
    ):
        op.create_index(name, "parking_convenience_orders", [column], unique=False)

    op.create_table(
        "parking_convenience_order_items",
        sa.Column("order_id", sa.CHAR(length=36), nullable=False),
        sa.Column("product_id", sa.CHAR(length=36), nullable=False),
        sa.Column("quantity", sa.Integer(), nullable=False, server_default="1"),
        sa.Column("unit_price", sa.Float(), nullable=False, server_default="0"),
        sa.Column("total_price", sa.Float(), nullable=False, server_default="0"),
        sa.Column("id", sa.CHAR(length=36), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
        sa.ForeignKeyConstraint(["order_id"], ["parking_convenience_orders.id"]),
        sa.ForeignKeyConstraint(["product_id"], ["parking_convenience_products.id"]),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_parking_convenience_order_items_order_id", "parking_convenience_order_items", ["order_id"], unique=False)


def downgrade() -> None:
    op.drop_index("ix_parking_convenience_order_items_order_id", table_name="parking_convenience_order_items")
    op.drop_table("parking_convenience_order_items")
    for name in (
        "ix_parking_convenience_orders_customer_cpf",
        "ix_parking_convenience_orders_customer_user_id",
        "ix_parking_convenience_orders_parking_id",
        "ix_parking_convenience_orders_tenant_id",
    ):
        op.drop_index(name, table_name="parking_convenience_orders")
    op.drop_table("parking_convenience_orders")
