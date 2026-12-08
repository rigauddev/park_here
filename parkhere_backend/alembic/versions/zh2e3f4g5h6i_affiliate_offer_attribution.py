"""persist referral-link attribution for tourism reservations"""

from alembic import op
import sqlalchemy as sa


revision = "zh2e3f4g5h6i"
down_revision = "zg1d2e3f4g5h"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("affiliate_service_links", sa.Column("offer_id", sa.String(36), nullable=True))
    op.create_index("ix_affiliate_service_links_offer_id", "affiliate_service_links", ["offer_id"])
    op.add_column("tourism_reservations", sa.Column("affiliate_link_id", sa.String(36), nullable=True))
    op.create_index("ix_tourism_reservations_affiliate_link_id", "tourism_reservations", ["affiliate_link_id"])


def downgrade():
    op.drop_index("ix_tourism_reservations_affiliate_link_id", table_name="tourism_reservations")
    op.drop_column("tourism_reservations", "affiliate_link_id")
    op.drop_index("ix_affiliate_service_links_offer_id", table_name="affiliate_service_links")
    op.drop_column("affiliate_service_links", "offer_id")
