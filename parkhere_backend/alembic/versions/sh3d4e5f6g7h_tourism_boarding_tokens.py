"""add short lived tourism boarding credentials

Revision ID: sh3d4e5f6g7h
Revises: sh2c3d4e5f6g
"""

from alembic import op
import sqlalchemy as sa

revision = "sh3d4e5f6g7h"
down_revision = "sh2c3d4e5f6g"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("tourism_reservation_participants", sa.Column("boarding_token_hash", sa.String(length=128), nullable=True))
    op.add_column("tourism_reservation_participants", sa.Column("boarding_token_expires_at", sa.DateTime(timezone=True), nullable=True))
    op.add_column("tourism_reservation_participants", sa.Column("boarding_sent_at", sa.DateTime(timezone=True), nullable=True))
    op.create_index("ix_tourism_participants_boarding_token_hash", "tourism_reservation_participants", ["boarding_token_hash"])


def downgrade():
    op.drop_index("ix_tourism_participants_boarding_token_hash", table_name="tourism_reservation_participants")
    op.drop_column("tourism_reservation_participants", "boarding_sent_at")
    op.drop_column("tourism_reservation_participants", "boarding_token_expires_at")
    op.drop_column("tourism_reservation_participants", "boarding_token_hash")
