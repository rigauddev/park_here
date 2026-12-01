"""add partner operator compensation fields"""
from alembic import op
import sqlalchemy as sa

revision = "xa6y7z8a9b0c"
down_revision = "vw5x6y7z8a9b"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("users", sa.Column("commission_type", sa.String(length=20), nullable=False, server_default="percentage"))
    op.add_column("users", sa.Column("commission_value", sa.Float(), nullable=True))
    op.add_column("users", sa.Column("salary_amount", sa.Float(), nullable=True))


def downgrade():
    op.drop_column("users", "salary_amount")
    op.drop_column("users", "commission_value")
    op.drop_column("users", "commission_type")
