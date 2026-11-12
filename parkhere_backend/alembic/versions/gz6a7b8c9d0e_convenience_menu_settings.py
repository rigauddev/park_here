"""add convenience online menu settings

Revision ID: gz6a7b8c9d0e
Revises: gy5z6a7b8c9d
"""

from alembic import op
import sqlalchemy as sa


revision = "gz6a7b8c9d0e"
down_revision = "gy5z6a7b8c9d"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "parking_convenience_settings",
        sa.Column("parking_id", sa.String(length=36), nullable=False),
        sa.Column("menu_enabled", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("cover_charge_enabled", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("cover_charge", sa.Float(), nullable=False, server_default="0"),
        sa.Column("waiter_service_enabled", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("waiter_service_percent", sa.Float(), nullable=False, server_default="10"),
        sa.Column("id", sa.CHAR(length=36), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
        sa.ForeignKeyConstraint(["parking_id"], ["parkings.id"]),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("parking_id"),
    )
    op.create_index("ix_parking_convenience_settings_parking_id", "parking_convenience_settings", ["parking_id"], unique=False)


def downgrade() -> None:
    op.drop_index("ix_parking_convenience_settings_parking_id", table_name="parking_convenience_settings")
    op.drop_table("parking_convenience_settings")
