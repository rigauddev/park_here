"""Persist provider payment intents for tourism reservations.

Revision ID: re9f0a1b2c3d
Revises: rd8e9f0a1b2c
"""

from alembic import op
import sqlalchemy as sa


revision = "re9f0a1b2c3d"
down_revision = "rd8e9f0a1b2c"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "tourism_payment_intents",
        sa.Column("id", sa.CHAR(36), primary_key=True),
        sa.Column("reservation_id", sa.String(36), sa.ForeignKey("tourism_reservations.id"), nullable=False),
        sa.Column("tenant_id", sa.String(36), sa.ForeignKey("tenants.id"), nullable=False),
        sa.Column("provider", sa.String(40), nullable=False, server_default="mock"),
        sa.Column("method", sa.String(30), nullable=False),
        sa.Column("status", sa.String(30), nullable=False, server_default="requires_payment"),
        sa.Column("amount", sa.Float(), nullable=False, server_default="0"),
        sa.Column("currency", sa.String(3), nullable=False, server_default="BRL"),
        sa.Column("external_reference", sa.String(120), nullable=False),
        sa.Column("provider_payment_id", sa.String(120), nullable=True),
        sa.Column("qr_code", sa.Text(), nullable=True),
        sa.Column("checkout_url", sa.String(500), nullable=True),
        sa.Column("proof_url", sa.String(500), nullable=True),
        sa.Column("confirmed_at", sa.DateTime(), nullable=True),
        sa.Column("created_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
        sa.Column("updated_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
        sa.Column("deleted_at", sa.DateTime(), nullable=True),
        sa.UniqueConstraint("external_reference", name="uq_tourism_payment_intents_external_reference"),
    )
    op.create_index("ix_tourism_payment_intents_reservation_id", "tourism_payment_intents", ["reservation_id"])
    op.create_index("ix_tourism_payment_intents_tenant_id", "tourism_payment_intents", ["tenant_id"])
    op.create_index("ix_tourism_payment_intents_external_reference", "tourism_payment_intents", ["external_reference"])
    op.create_index("ix_tourism_payment_intents_provider_payment_id", "tourism_payment_intents", ["provider_payment_id"])


def downgrade():
    op.drop_table("tourism_payment_intents")
