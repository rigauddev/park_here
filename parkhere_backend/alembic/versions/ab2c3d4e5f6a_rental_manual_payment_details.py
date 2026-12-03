"""store assisted rental payment surcharge and installments"""
from alembic import op
import sqlalchemy as sa

revision = "ab2c3d4e5f6a"
down_revision = "aa1b2c3d4e5f"
branch_labels = None
depends_on = None


def upgrade():
    table = "rental_reservations"
    op.add_column(table, sa.Column("payment_surcharge_percent", sa.Float(), nullable=False, server_default="0"))
    op.add_column(table, sa.Column("payment_surcharge_amount", sa.Float(), nullable=False, server_default="0"))
    op.add_column(table, sa.Column("payment_installments", sa.Integer(), nullable=False, server_default="1"))
    op.add_column(table, sa.Column("payment_installment_amount", sa.Float(), nullable=False, server_default="0"))
    op.add_column(table, sa.Column("payment_total_amount", sa.Float(), nullable=False, server_default="0"))


def downgrade():
    table = "rental_reservations"
    for name in (
        "payment_total_amount",
        "payment_installment_amount",
        "payment_installments",
        "payment_surcharge_amount",
        "payment_surcharge_percent",
    ):
        op.drop_column(table, name)
