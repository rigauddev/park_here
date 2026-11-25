"""Track convenience order closure, WhatsApp handoff and tip ratings.

Revision ID: qr7s8t9u0v1w
Revises: hl7m8n9o0p1q
"""
from alembic import op
import sqlalchemy as sa

revision = "qr7s8t9u0v1w"
down_revision = "hl7m8n9o0p1q"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("parking_convenience_orders", sa.Column("closed_at", sa.DateTime(), nullable=True))
    op.add_column("parking_convenience_orders", sa.Column("closed_by_id", sa.String(length=36), nullable=True))
    op.add_column("parking_convenience_orders", sa.Column("closure_source", sa.String(length=20), nullable=True))
    op.add_column("parking_convenience_orders", sa.Column("whatsapp_sent_at", sa.DateTime(), nullable=True))
    op.add_column("parking_convenience_orders", sa.Column("tip_food_rating", sa.Integer(), nullable=True))
    op.add_column("parking_convenience_orders", sa.Column("tip_service_rating", sa.Integer(), nullable=True))
    op.add_column("parking_convenience_orders", sa.Column("tip_space_rating", sa.Integer(), nullable=True))
    op.create_foreign_key(
        "fk_convenience_order_closed_by", "parking_convenience_orders", "users", ["closed_by_id"], ["id"]
    )


def downgrade() -> None:
    op.drop_constraint("fk_convenience_order_closed_by", "parking_convenience_orders", type_="foreignkey")
    for name in ("tip_space_rating", "tip_service_rating", "tip_food_rating", "whatsapp_sent_at", "closure_source", "closed_by_id", "closed_at"):
        op.drop_column("parking_convenience_orders", name)
