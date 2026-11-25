"""Add tourism fleet, fuel inventory and offer vessel linkage."""
from alembic import op
import sqlalchemy as sa

revision = "qt9u0v1w2x3y"
# Keep the tourism extension on the current linear migration chain.  The
# earlier draft branched from the geolocation migration and left two Alembic
# heads, which made fresh containers stop before creating these tables.
down_revision = "ia9y0z1a2b3c"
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
        "tourism_fleet",
        sa.Column("id", sa.CHAR(36), primary_key=True),
        sa.Column("tenant_id", sa.String(36), sa.ForeignKey("tenants.id"), nullable=False, index=True),
        sa.Column("unit_id", sa.String(36), sa.ForeignKey("tourism_units.id"), nullable=False, index=True),
        sa.Column("transport_mode", sa.String(20), nullable=False, server_default="aquatic"),
        sa.Column("category", sa.String(40), nullable=False, server_default="boat"),
        sa.Column("name", sa.String(160), nullable=False),
        sa.Column("serial_number", sa.String(80), nullable=True),
        sa.Column("registration_number", sa.String(80), nullable=True),
        sa.Column("passenger_capacity", sa.Integer(), nullable=False, server_default="1"),
        sa.Column("crew_capacity", sa.Integer(), nullable=False, server_default="1"),
        sa.Column("fuel_capacity_liters", sa.Float(), nullable=True),
        sa.Column("engine_brand", sa.String(80), nullable=True),
        sa.Column("engine_model", sa.String(80), nullable=True),
        sa.Column("manual_url", sa.String(500), nullable=True),
        sa.Column("document_url", sa.String(500), nullable=True),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default="1"),
        *_timestamps(),
    )
    op.create_table(
        "tourism_inventory_items",
        sa.Column("id", sa.CHAR(36), primary_key=True),
        sa.Column("tenant_id", sa.String(36), sa.ForeignKey("tenants.id"), nullable=False, index=True),
        sa.Column("unit_id", sa.String(36), sa.ForeignKey("tourism_units.id"), nullable=False, index=True),
        sa.Column("name", sa.String(120), nullable=False),
        sa.Column("unit", sa.String(20), nullable=False, server_default="litro"),
        sa.Column("quantity", sa.Float(), nullable=False, server_default="0"),
        sa.Column("minimum_quantity", sa.Float(), nullable=False, server_default="0"),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default="1"),
        *_timestamps(),
    )
    op.add_column("tourism_offers", sa.Column("fleet_id", sa.String(36), sa.ForeignKey("tourism_fleet.id"), nullable=True))
    op.add_column("tourism_offers", sa.Column("fuel_liters_per_trip", sa.Float(), nullable=True))
    op.add_column("tourism_offers", sa.Column("crew_capacity", sa.Integer(), nullable=True))
    op.create_index("ix_tourism_offers_fleet_id", "tourism_offers", ["fleet_id"])
    op.add_column("tourism_reservations", sa.Column("fleet_id", sa.String(36), sa.ForeignKey("tourism_fleet.id"), nullable=True))
    op.add_column("tourism_reservations", sa.Column("fuel_liters_used", sa.Float(), nullable=True))
    op.add_column("tourism_reservations", sa.Column("checkin_at", sa.DateTime(timezone=True), nullable=True))
    op.add_column("tourism_reservations", sa.Column("checkin_by_id", sa.String(36), sa.ForeignKey("users.id"), nullable=True))
    op.create_index("ix_tourism_reservations_fleet_id", "tourism_reservations", ["fleet_id"])
    op.create_table(
        "tourism_fuel_logs",
        sa.Column("id", sa.CHAR(36), primary_key=True),
        sa.Column("tenant_id", sa.String(36), sa.ForeignKey("tenants.id"), nullable=False, index=True),
        sa.Column("unit_id", sa.String(36), sa.ForeignKey("tourism_units.id"), nullable=False, index=True),
        sa.Column("fleet_id", sa.String(36), sa.ForeignKey("tourism_fleet.id"), nullable=False, index=True),
        sa.Column("reservation_id", sa.String(36), sa.ForeignKey("tourism_reservations.id"), nullable=True, index=True),
        sa.Column("liters", sa.Float(), nullable=False),
        sa.Column("cost", sa.Float(), nullable=True),
        sa.Column("recorded_by_id", sa.String(36), sa.ForeignKey("users.id"), nullable=False),
        sa.Column("notes", sa.Text(), nullable=True),
        *_timestamps(),
    )


def downgrade():
    op.drop_table("tourism_fuel_logs")
    op.drop_index("ix_tourism_reservations_fleet_id", table_name="tourism_reservations")
    for name in ("checkin_by_id", "checkin_at", "fuel_liters_used", "fleet_id"):
        op.drop_column("tourism_reservations", name)
    op.drop_index("ix_tourism_offers_fleet_id", table_name="tourism_offers")
    for name in ("crew_capacity", "fuel_liters_per_trip", "fleet_id"):
        op.drop_column("tourism_offers", name)
    op.drop_table("tourism_inventory_items")
    op.drop_table("tourism_fleet")
