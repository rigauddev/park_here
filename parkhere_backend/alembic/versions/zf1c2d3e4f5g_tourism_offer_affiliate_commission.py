"""store affiliate commission rules per tourism offer"""

from alembic import op
import sqlalchemy as sa


revision = "zf1c2d3e4f5g"
# The repository already had a parallel map-visibility branch. Joining both
# heads here keeps the normal `alembic upgrade head` command deterministic.
down_revision = ("ze0b1c2d3e4f", "ae5f6a7b8c9d")
branch_labels = None
depends_on = None


def upgrade():
    op.add_column(
        "tourism_offers",
        sa.Column("affiliate_commission_type", sa.String(20), nullable=False, server_default="percentage"),
    )
    op.add_column(
        "tourism_offers",
        sa.Column("affiliate_commission_value", sa.Float(), nullable=False, server_default="0"),
    )


def downgrade():
    op.drop_column("tourism_offers", "affiliate_commission_value")
    op.drop_column("tourism_offers", "affiliate_commission_type")
