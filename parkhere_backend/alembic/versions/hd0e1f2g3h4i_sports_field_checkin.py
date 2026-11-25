"""add simple sports field check-in and checkout audit fields

Revision ID: hd0e1f2g3h4i
Revises: hc9d0e1f2g3h
"""
from alembic import op
import sqlalchemy as sa

revision = "hd0e1f2g3h4i"
down_revision = "hc9d0e1f2g3h"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("sports_field_reservations", sa.Column("checked_in_at", sa.DateTime(timezone=True), nullable=True))
    op.add_column("sports_field_reservations", sa.Column("checked_out_at", sa.DateTime(timezone=True), nullable=True))
    op.add_column("sports_field_reservations", sa.Column("checked_in_by_id", sa.CHAR(36), nullable=True))
    op.add_column("sports_field_reservations", sa.Column("checked_out_by_id", sa.CHAR(36), nullable=True))
    op.create_foreign_key("fk_sports_reservation_checkin_user", "sports_field_reservations", "users", ["checked_in_by_id"], ["id"])
    op.create_foreign_key("fk_sports_reservation_checkout_user", "sports_field_reservations", "users", ["checked_out_by_id"], ["id"])


def downgrade() -> None:
    op.drop_constraint("fk_sports_reservation_checkout_user", "sports_field_reservations", type_="foreignkey")
    op.drop_constraint("fk_sports_reservation_checkin_user", "sports_field_reservations", type_="foreignkey")
    for name in ("checked_out_by_id", "checked_in_by_id", "checked_out_at", "checked_in_at"):
        op.drop_column("sports_field_reservations", name)
