"""add partner map visibility flag"""
from alembic import op
import sqlalchemy as sa

revision = "ae5f6a7b8c9d"
down_revision = "ad4e5f6a7b8c"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column(
        "partner_profiles",
        sa.Column("is_map_visible", sa.Boolean(), nullable=False, server_default=sa.true()),
    )


def downgrade():
    op.drop_column("partner_profiles", "is_map_visible")
