"""Store centralized payment settings for sports units."""
from alembic import op
import sqlalchemy as sa

revision = "zo9j0k1l2m3n"
down_revision = "zn8i9j0k1l2m"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("parkings", sa.Column("sports_payment_methods", sa.Text(), nullable=False, server_default='["pix","credit_card","debit_card","cash"]'))
    op.add_column("parkings", sa.Column("sports_online_payment_enabled", sa.Boolean(), nullable=False, server_default=sa.true()))


def downgrade() -> None:
    op.drop_column("parkings", "sports_online_payment_enabled")
    op.drop_column("parkings", "sports_payment_methods")
