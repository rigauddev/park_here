"""Add a human-friendly number to tourism reservations."""
from alembic import op
import sqlalchemy as sa

revision = "hz8x9y0z1a2b"
down_revision = "hy7w8x9y0z1a"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("tourism_reservations", sa.Column("reservation_number", sa.String(20), nullable=True))
    op.create_index("ix_tourism_reservations_reservation_number", "tourism_reservations", ["reservation_number"], unique=True)


def downgrade():
    op.drop_index("ix_tourism_reservations_reservation_number", table_name="tourism_reservations")
    op.drop_column("tourism_reservations", "reservation_number")
