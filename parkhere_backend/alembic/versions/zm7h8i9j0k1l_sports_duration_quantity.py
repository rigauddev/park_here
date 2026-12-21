"""Configure sports reservation granularity and field quantity."""
from alembic import op
import sqlalchemy as sa

revision = "zm7h8i9j0k1l"
down_revision = "zi3f4g5h6j7k"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("parkings", sa.Column("sports_min_duration_minutes", sa.Integer(), nullable=False, server_default="60"))
    op.add_column("parkings", sa.Column("sports_time_increment_minutes", sa.Integer(), nullable=False, server_default="10"))
    op.add_column("sports_fields", sa.Column("quantity", sa.Integer(), nullable=False, server_default="1"))


def downgrade() -> None:
    op.drop_column("sports_fields", "quantity")
    op.drop_column("parkings", "sports_time_increment_minutes")
    op.drop_column("parkings", "sports_min_duration_minutes")
