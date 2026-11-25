"""Add common operating-hours JSON to service units."""
from alembic import op
import sqlalchemy as sa

revision = "ht2r3s4t5u6v"
down_revision = "hp1q2r3s4t5u"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("rental_companies", sa.Column("operating_hours", sa.Text(), nullable=True))
    op.add_column("tourism_units", sa.Column("operating_hours", sa.Text(), nullable=True))


def downgrade():
    op.drop_column("tourism_units", "operating_hours")
    op.drop_column("rental_companies", "operating_hours")
