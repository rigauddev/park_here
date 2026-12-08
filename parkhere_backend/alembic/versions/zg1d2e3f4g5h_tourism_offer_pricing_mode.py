"""store whether a tourism offer is priced per person or per reservation"""

from alembic import op
import sqlalchemy as sa


revision = "zg1d2e3f4g5h"
down_revision = "zf1c2d3e4f5g"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column(
        "tourism_offers",
        sa.Column("pricing_mode", sa.String(20), nullable=False, server_default="per_person"),
    )


def downgrade():
    op.drop_column("tourism_offers", "pricing_mode")
