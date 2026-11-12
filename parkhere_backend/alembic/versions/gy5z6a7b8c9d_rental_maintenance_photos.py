"""add maintenance part details and photo references"""

from alembic import op
import sqlalchemy as sa


revision = "gy5z6a7b8c9d"
down_revision = "gx4y5z6a7b8c"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("rental_maintenances", sa.Column("part_details", sa.JSON(), nullable=True))
    op.add_column("rental_maintenances", sa.Column("photo_urls", sa.JSON(), nullable=True))


def downgrade():
    op.drop_column("rental_maintenances", "photo_urls")
    op.drop_column("rental_maintenances", "part_details")
