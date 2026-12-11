"""Persist module-level sports reservation settings per unit."""

from alembic import op
import sqlalchemy as sa

revision = "zi3f4g5h6j7k"
down_revision = "zh2e3f4g5h6i"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("parkings", sa.Column("sports_approval_mode", sa.String(20), nullable=False, server_default="recurring"))
    op.add_column("parkings", sa.Column("sports_allow_split_payment", sa.Boolean(), nullable=False, server_default="1"))
    op.add_column("parkings", sa.Column("sports_checkin_mode", sa.String(20), nullable=False, server_default="checkin_checkout"))


def downgrade():
    op.drop_column("parkings", "sports_checkin_mode")
    op.drop_column("parkings", "sports_allow_split_payment")
    op.drop_column("parkings", "sports_approval_mode")
