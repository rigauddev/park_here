"""Add the car-wash service unit and vehicle-size pricing."""
from alembic import op
import sqlalchemy as sa

revision = "qu0v1w2x3y4z"
down_revision = "qt9u0v1w2x3y"
branch_labels = None
depends_on = None


def _timestamps():
    return [
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
    ]


def upgrade():
    op.create_table(
        "car_wash_units",
        sa.Column("id", sa.CHAR(36), primary_key=True),
        sa.Column("tenant_id", sa.String(36), sa.ForeignKey("tenants.id"), nullable=False, index=True),
        sa.Column("parent_unit_id", sa.String(36), nullable=True, index=True),
        sa.Column("name", sa.String(160), nullable=False),
        sa.Column("address", sa.String(240), nullable=True),
        sa.Column("city", sa.String(120), nullable=True, index=True),
        sa.Column("latitude", sa.Float(), nullable=True),
        sa.Column("longitude", sa.Float(), nullable=True),
        sa.Column("operating_hours", sa.Text(), nullable=True),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default="1"),
        *_timestamps(),
    )
    op.create_table(
        "car_wash_services",
        sa.Column("id", sa.CHAR(36), primary_key=True),
        sa.Column("unit_id", sa.String(36), sa.ForeignKey("car_wash_units.id"), nullable=False, index=True),
        sa.Column("name", sa.String(160), nullable=False),
        sa.Column("description", sa.Text(), nullable=True),
        sa.Column("small_vehicle_price", sa.Float(), nullable=False, server_default="0"),
        sa.Column("medium_vehicle_price", sa.Float(), nullable=False, server_default="0"),
        sa.Column("large_vehicle_price", sa.Float(), nullable=False, server_default="0"),
        sa.Column("truck_vehicle_price", sa.Float(), nullable=False, server_default="0"),
        sa.Column("duration_minutes", sa.Integer(), nullable=True),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default="1"),
        *_timestamps(),
    )


def downgrade():
    op.drop_table("car_wash_services")
    op.drop_table("car_wash_units")
