"""allow each tourism offer to override its reservation fee"""
from alembic import op
import sqlalchemy as sa

revision = "yd9a0b1c2d3e"
down_revision = "yc8z9a0b1c2d"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("tourism_offers", sa.Column("reservation_fee_mode", sa.String(length=16), nullable=False, server_default="none"))
    op.add_column("tourism_offers", sa.Column("reservation_fee_value", sa.Float(), nullable=False, server_default="0"))


def downgrade():
    op.drop_column("tourism_offers", "reservation_fee_value")
    op.drop_column("tourism_offers", "reservation_fee_mode")
