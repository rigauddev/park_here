"""configure optional convenience charges and tips

Revision ID: hb8c9d0e1f2g
Revises: ha7b8c9d0e1f
"""

from alembic import op
import sqlalchemy as sa


revision = "hb8c9d0e1f2g"
down_revision = "ha7b8c9d0e1f"
branch_labels = None
depends_on = None


def upgrade() -> None:
    for table, columns in {
        "parking_convenience_settings": [
            sa.Column("cover_charge_required", sa.Boolean(), nullable=False, server_default=sa.false()),
            sa.Column("waiter_service_required", sa.Boolean(), nullable=False, server_default=sa.false()),
            sa.Column("waiter_pix_key", sa.String(length=120), nullable=True),
            sa.Column("tips_enabled", sa.Boolean(), nullable=False, server_default=sa.false()),
            sa.Column("tip_food_enabled", sa.Boolean(), nullable=False, server_default=sa.true()),
            sa.Column("tip_service_enabled", sa.Boolean(), nullable=False, server_default=sa.true()),
        ],
        "parking_convenience_orders": [
            sa.Column("cover_selected", sa.Boolean(), nullable=False, server_default=sa.false()),
            sa.Column("waiter_service_selected", sa.Boolean(), nullable=False, server_default=sa.false()),
            sa.Column("tip_amount", sa.Float(), nullable=False, server_default="0"),
            sa.Column("tip_food_amount", sa.Float(), nullable=False, server_default="0"),
            sa.Column("tip_service_amount", sa.Float(), nullable=False, server_default="0"),
            sa.Column("tip_reason", sa.String(length=120), nullable=True),
            sa.Column("tip_split_mode", sa.String(length=20), nullable=True),
        ],
    }.items():
        for column in columns:
            op.add_column(table, column)


def downgrade() -> None:
    for table, names in {
        "parking_convenience_orders": (
            "tip_split_mode", "tip_reason", "tip_service_amount", "tip_food_amount",
            "tip_amount", "waiter_service_selected", "cover_selected",
        ),
        "parking_convenience_settings": (
            "tip_service_enabled", "tip_food_enabled", "tips_enabled",
            "waiter_pix_key", "waiter_service_required", "cover_charge_required",
        ),
    }.items():
        for name in names:
            op.drop_column(table, name)
