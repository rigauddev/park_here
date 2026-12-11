"""Store payment details for each sports reservation participant."""

from alembic import op
import sqlalchemy as sa

revision = "zk5h6j7k8l9m"
down_revision = "zj4g5h6j7k8l"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("sports_reservation_participants", sa.Column("payment_method", sa.String(30), nullable=True))
    op.add_column("sports_reservation_participants", sa.Column("payment_transaction_number", sa.String(120), nullable=True))


def downgrade():
    op.drop_column("sports_reservation_participants", "payment_transaction_number")
    op.drop_column("sports_reservation_participants", "payment_method")
