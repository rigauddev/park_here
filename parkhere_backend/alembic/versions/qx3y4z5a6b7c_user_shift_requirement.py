"""Make shift requirement explicit per user."""
from alembic import op
import sqlalchemy as sa

revision = "qx3y4z5a6b7c"
down_revision = "qw2x3y4z5a6b"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("users", sa.Column("requires_shift", sa.Boolean(), nullable=False, server_default="1"))


def downgrade():
    op.drop_column("users", "requires_shift")
