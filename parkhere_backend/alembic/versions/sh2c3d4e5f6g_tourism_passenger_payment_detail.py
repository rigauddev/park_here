"""Add passenger-facing tourism reservation and payment detail fields.

Revision ID: sh2c3d4e5f6g
Revises: rg1b2c3d4e5f
"""

from alembic import op
import sqlalchemy as sa


revision = "sh2c3d4e5f6g"
down_revision = "rg1b2c3d4e5f"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("tourism_offers", sa.Column("boarding_instructions", sa.Text(), nullable=True))
    op.add_column(
        "tourism_offers",
        sa.Column("max_discount_percent", sa.Float(), nullable=False, server_default="0"),
    )
    op.add_column("tourism_departures", sa.Column("departure_number", sa.String(24), nullable=True))
    op.create_unique_constraint("uq_tourism_departures_number", "tourism_departures", ["departure_number"])
    op.create_index("ix_tourism_departures_number", "tourism_departures", ["departure_number"])
    op.add_column("tourism_reservation_participants", sa.Column("email", sa.String(255), nullable=True))
    op.add_column(
        "tourism_reservation_participants",
        sa.Column("life_vest_requested", sa.Boolean(), nullable=False, server_default=sa.false()),
    )
    op.add_column("tourism_payment_intents", sa.Column("transaction_reference", sa.String(120), nullable=True))
    op.create_index("ix_tourism_payment_intents_transaction_reference", "tourism_payment_intents", ["transaction_reference"])


def downgrade():
    op.drop_index("ix_tourism_payment_intents_transaction_reference", table_name="tourism_payment_intents")
    op.drop_column("tourism_payment_intents", "transaction_reference")
    op.drop_column("tourism_reservation_participants", "life_vest_requested")
    op.drop_column("tourism_reservation_participants", "email")
    op.drop_index("ix_tourism_departures_number", table_name="tourism_departures")
    op.drop_constraint("uq_tourism_departures_number", "tourism_departures", type_="unique")
    op.drop_column("tourism_departures", "departure_number")
    op.drop_column("tourism_offers", "max_discount_percent")
    op.drop_column("tourism_offers", "boarding_instructions")
