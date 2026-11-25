"""Add tourism itinerary, vehicle inspection and participant boarding data.

Revision ID: rg1b2c3d4e5f
Revises: rf0a1b2c3d4e
"""

from alembic import op
import sqlalchemy as sa


revision = "rg1b2c3d4e5f"
down_revision = "rf0a1b2c3d4e"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("tourism_offers", sa.Column("itinerary", sa.Text(), nullable=True))
    op.add_column("tourism_departures", sa.Column("operator_id", sa.String(36), nullable=True))
    op.create_foreign_key("fk_tourism_departures_operator", "tourism_departures", "users", ["operator_id"], ["id"])
    op.create_index("ix_tourism_departures_operator_id", "tourism_departures", ["operator_id"])

    op.add_column("tourism_reservation_participants", sa.Column("checkin_code", sa.String(48), nullable=True))
    op.add_column("tourism_reservation_participants", sa.Column("checked_in_at", sa.DateTime(), nullable=True))
    op.add_column("tourism_reservation_participants", sa.Column("checked_in_by_id", sa.String(36), nullable=True))
    op.create_foreign_key("fk_tourism_participant_checkin_user", "tourism_reservation_participants", "users", ["checked_in_by_id"], ["id"])
    op.create_index("ix_tourism_reservation_participants_checkin_code", "tourism_reservation_participants", ["checkin_code"], unique=True)

    op.add_column("tourism_trip_stops", sa.Column("latitude", sa.Float(), nullable=True))
    op.add_column("tourism_trip_stops", sa.Column("longitude", sa.Float(), nullable=True))

    op.create_table(
        "tourism_vehicle_checkins",
        sa.Column("id", sa.CHAR(36), primary_key=True),
        sa.Column("departure_id", sa.String(36), sa.ForeignKey("tourism_departures.id"), nullable=False, unique=True),
        sa.Column("tenant_id", sa.String(36), sa.ForeignKey("tenants.id"), nullable=False),
        sa.Column("unit_id", sa.String(36), sa.ForeignKey("tourism_units.id"), nullable=False),
        sa.Column("fleet_id", sa.String(36), sa.ForeignKey("tourism_fleet.id"), nullable=False),
        sa.Column("operator_id", sa.String(36), sa.ForeignKey("users.id"), nullable=False),
        sa.Column("photo_urls", sa.Text(), nullable=True),
        sa.Column("checklist", sa.Text(), nullable=True),
        sa.Column("fuel_before_liters", sa.Float(), nullable=True),
        sa.Column("fuel_refueled_liters", sa.Float(), nullable=True),
        sa.Column("meter_reading", sa.Float(), nullable=True),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("checked_in_at", sa.DateTime(), nullable=False),
        sa.Column("checked_out_at", sa.DateTime(), nullable=True),
        sa.Column("created_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
        sa.Column("updated_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
        sa.Column("deleted_at", sa.DateTime(), nullable=True),
    )
    op.create_index("ix_tourism_vehicle_checkins_tenant_id", "tourism_vehicle_checkins", ["tenant_id"])
    op.create_index("ix_tourism_vehicle_checkins_unit_id", "tourism_vehicle_checkins", ["unit_id"])
    op.create_index("ix_tourism_vehicle_checkins_fleet_id", "tourism_vehicle_checkins", ["fleet_id"])

    op.create_table(
        "tourism_operation_incidents",
        sa.Column("id", sa.CHAR(36), primary_key=True),
        sa.Column("departure_id", sa.String(36), sa.ForeignKey("tourism_departures.id"), nullable=False),
        sa.Column("reservation_id", sa.String(36), sa.ForeignKey("tourism_reservations.id"), nullable=True),
        sa.Column("tenant_id", sa.String(36), sa.ForeignKey("tenants.id"), nullable=False),
        sa.Column("reported_by_id", sa.String(36), sa.ForeignKey("users.id"), nullable=False),
        sa.Column("description", sa.Text(), nullable=False),
        sa.Column("photo_urls", sa.Text(), nullable=True),
        sa.Column("created_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
        sa.Column("updated_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
        sa.Column("deleted_at", sa.DateTime(), nullable=True),
    )
    op.create_index("ix_tourism_operation_incidents_departure_id", "tourism_operation_incidents", ["departure_id"])
    op.create_index("ix_tourism_operation_incidents_reservation_id", "tourism_operation_incidents", ["reservation_id"])
    op.create_index("ix_tourism_operation_incidents_tenant_id", "tourism_operation_incidents", ["tenant_id"])


def downgrade():
    op.drop_table("tourism_operation_incidents")
    op.drop_table("tourism_vehicle_checkins")
    op.drop_column("tourism_trip_stops", "longitude")
    op.drop_column("tourism_trip_stops", "latitude")
    op.drop_index("ix_tourism_reservation_participants_checkin_code", table_name="tourism_reservation_participants")
    op.drop_constraint("fk_tourism_participant_checkin_user", "tourism_reservation_participants", type_="foreignkey")
    op.drop_column("tourism_reservation_participants", "checked_in_by_id")
    op.drop_column("tourism_reservation_participants", "checked_in_at")
    op.drop_column("tourism_reservation_participants", "checkin_code")
    op.drop_index("ix_tourism_departures_operator_id", table_name="tourism_departures")
    op.drop_constraint("fk_tourism_departures_operator", "tourism_departures", type_="foreignkey")
    op.drop_column("tourism_departures", "operator_id")
    op.drop_column("tourism_offers", "itinerary")
