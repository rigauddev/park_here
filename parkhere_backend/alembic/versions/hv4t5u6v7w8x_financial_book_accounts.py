"""Add source/destination account to the partner cash book."""
from alembic import op
import sqlalchemy as sa

revision = "hv4t5u6v7w8x"
down_revision = "hu3s4t5u6v7w"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("financial_entries", sa.Column("account_name", sa.String(120), nullable=True))


def downgrade():
    op.drop_column("financial_entries", "account_name")
