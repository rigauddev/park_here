"""Add daily prices to rental accessories."""

from alembic import op
import sqlalchemy as sa

revision = "hm8n9o0p1q2r"
down_revision = "qs8t9u0v1w2x"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("rental_items", sa.Column("price_per_day", sa.Float(), nullable=False, server_default="0"))


def downgrade():
    op.drop_column("rental_items", "price_per_day")
