"""Record itinerary progress per departure."""
from alembic import op
import sqlalchemy as sa

revision = "rb7c8d9e0f1a"
down_revision = "ra6b7c8d9e0f"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "tourism_trip_stops",
        sa.Column("id", sa.CHAR(36), primary_key=True),
        sa.Column("offer_id", sa.String(36), sa.ForeignKey("tourism_offers.id"), nullable=False),
        sa.Column("recorded_by", sa.String(36), sa.ForeignKey("users.id"), nullable=False),
        sa.Column("trip_date", sa.Date(), nullable=False),
        sa.Column("label", sa.String(160), nullable=False),
        sa.Column("created_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
        sa.Column("updated_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
        sa.Column("deleted_at", sa.DateTime()),
    )
    op.create_index("ix_tourism_trip_stops_offer_id", "tourism_trip_stops", ["offer_id"])


def downgrade():
    op.drop_table("tourism_trip_stops")
