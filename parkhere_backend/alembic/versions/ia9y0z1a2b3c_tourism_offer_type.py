"""Classify tourism offers for catalog filters."""
from alembic import op
import sqlalchemy as sa
revision = "ia9y0z1a2b3c"
down_revision = "hz8x9y0z1a2b"
branch_labels = None
depends_on = None
def upgrade():
    op.add_column("tourism_offers", sa.Column("offer_type", sa.String(40), nullable=False, server_default="passeio"))
def downgrade():
    op.drop_column("tourism_offers", "offer_type")
