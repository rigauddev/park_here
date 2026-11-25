"""Store tourism passengers and their seller independently.

Revision ID: rc7d8e9f0a1b
Revises: rb7c8d9e0f1a
"""
from alembic import op
import sqlalchemy as sa


revision = "rc7d8e9f0a1b"
down_revision = "rb7c8d9e0f1a"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "tourism_reservation_participants",
        sa.Column("id", sa.CHAR(36), primary_key=True),
        sa.Column("reservation_id", sa.String(36), sa.ForeignKey("tourism_reservations.id"), nullable=False),
        sa.Column("name", sa.String(160), nullable=False),
        sa.Column("birth_date", sa.Date(), nullable=True),
        sa.Column("cpf", sa.String(14), nullable=True),
        sa.Column("phone", sa.String(30), nullable=True),
        sa.Column("payment_amount", sa.Float(), nullable=False, server_default="0"),
        sa.Column("payment_status", sa.String(24), nullable=False, server_default="pending"),
        sa.Column("seller_id", sa.String(36), sa.ForeignKey("users.id"), nullable=True),
        sa.Column("affiliate_code", sa.String(40), nullable=True),
        sa.Column("paid_at", sa.DateTime(), nullable=True),
        sa.Column("created_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
        sa.Column("updated_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
        sa.Column("deleted_at", sa.DateTime(), nullable=True),
    )
    op.create_index("ix_tourism_reservation_participants_reservation_id", "tourism_reservation_participants", ["reservation_id"])
    op.create_index("ix_tourism_reservation_participants_cpf", "tourism_reservation_participants", ["cpf"])
    op.create_index("ix_tourism_reservation_participants_seller_id", "tourism_reservation_participants", ["seller_id"])
    op.create_index("ix_tourism_reservation_participants_affiliate_code", "tourism_reservation_participants", ["affiliate_code"])


def downgrade():
    op.drop_table("tourism_reservation_participants")
