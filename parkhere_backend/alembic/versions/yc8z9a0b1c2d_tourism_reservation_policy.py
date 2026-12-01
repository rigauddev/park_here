"""configure tourism reservation fee and preserve its amount"""
from alembic import op
import sqlalchemy as sa

revision = "yc8z9a0b1c2d"
down_revision = "xb7y8z9a0b1c"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("tourism_units", sa.Column("reservation_fee_mode", sa.String(length=16), nullable=False, server_default="none"))
    op.add_column("tourism_units", sa.Column("reservation_fee_value", sa.Float(), nullable=False, server_default="0"))
    op.add_column("tourism_units", sa.Column("allow_operator_unpaid_confirmation", sa.Boolean(), nullable=False, server_default=sa.false()))
    op.add_column("tourism_reservations", sa.Column("reservation_fee_amount", sa.Float(), nullable=False, server_default="0"))


def downgrade():
    op.drop_column("tourism_reservations", "reservation_fee_amount")
    op.drop_column("tourism_units", "allow_operator_unpaid_confirmation")
    op.drop_column("tourism_units", "reservation_fee_value")
    op.drop_column("tourism_units", "reservation_fee_mode")
