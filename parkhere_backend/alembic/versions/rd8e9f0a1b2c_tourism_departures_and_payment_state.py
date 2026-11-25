"""Add independent tourism departures and payment totals.

Revision ID: rd8e9f0a1b2c
Revises: rc7d8e9f0a1b
"""
from alembic import op
import sqlalchemy as sa


revision = "rd8e9f0a1b2c"
down_revision = "rc7d8e9f0a1b"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "tourism_departures",
        sa.Column("id", sa.CHAR(36), primary_key=True),
        sa.Column("unit_id", sa.String(36), sa.ForeignKey("tourism_units.id"), nullable=False),
        sa.Column("offer_id", sa.String(36), sa.ForeignKey("tourism_offers.id"), nullable=False),
        sa.Column("fleet_id", sa.String(36), sa.ForeignKey("tourism_fleet.id"), nullable=True),
        sa.Column("departure_at", sa.DateTime(), nullable=False),
        sa.Column("capacity", sa.Integer(), nullable=False, server_default="1"),
        sa.Column("status", sa.String(24), nullable=False, server_default="open"),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("created_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
        sa.Column("updated_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
        sa.Column("deleted_at", sa.DateTime(), nullable=True),
    )
    op.create_index("ix_tourism_departures_unit_id", "tourism_departures", ["unit_id"])
    op.create_index("ix_tourism_departures_offer_id", "tourism_departures", ["offer_id"])
    op.create_index("ix_tourism_departures_fleet_id", "tourism_departures", ["fleet_id"])
    op.create_index("ix_tourism_departures_departure_at", "tourism_departures", ["departure_at"])
    op.alter_column("tourism_reservations", "customer_user_id", existing_type=sa.String(36), nullable=True)
    op.add_column("tourism_reservations", sa.Column("departure_id", sa.String(36), nullable=True))
    op.create_foreign_key("fk_tourism_reservation_departure", "tourism_reservations", "tourism_departures", ["departure_id"], ["id"])
    op.create_index("ix_tourism_reservations_departure_id", "tourism_reservations", ["departure_id"])
    op.add_column("tourism_reservations", sa.Column("amount_paid", sa.Float(), nullable=False, server_default="0"))
    op.add_column("tourism_reservations", sa.Column("payment_proof_url", sa.String(500), nullable=True))
    op.add_column("tourism_reservation_participants", sa.Column("promotion_code", sa.String(40), nullable=True))
    op.create_index("ix_tourism_reservation_participants_promotion_code", "tourism_reservation_participants", ["promotion_code"])
    op.add_column("operator_service_assignments", sa.Column("commission_type", sa.String(20), nullable=True))
    op.add_column("operator_service_assignments", sa.Column("commission_value", sa.Float(), nullable=True))


def downgrade():
    op.drop_column("operator_service_assignments", "commission_value")
    op.drop_column("operator_service_assignments", "commission_type")
    op.drop_index("ix_tourism_reservation_participants_promotion_code", table_name="tourism_reservation_participants")
    op.drop_column("tourism_reservation_participants", "promotion_code")
    op.drop_column("tourism_reservations", "payment_proof_url")
    op.drop_column("tourism_reservations", "amount_paid")
    op.drop_constraint("fk_tourism_reservation_departure", "tourism_reservations", type_="foreignkey")
    op.drop_index("ix_tourism_reservations_departure_id", table_name="tourism_reservations")
    op.drop_column("tourism_reservations", "departure_id")
    op.alter_column("tourism_reservations", "customer_user_id", existing_type=sa.String(36), nullable=False)
    op.drop_table("tourism_departures")
