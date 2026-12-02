"""snapshot operator and affiliate commissions on rental reservations"""
from alembic import op
import sqlalchemy as sa

revision = "ze0b1c2d3e4f"
down_revision = "yd9a0b1c2d3e"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("rental_reservations", sa.Column("affiliate_code", sa.String(80), nullable=True))
    op.add_column("rental_reservations", sa.Column("affiliate_commission_amount", sa.Float(), nullable=False, server_default="0"))
    op.add_column("rental_reservations", sa.Column("operator_commission_amount", sa.Float(), nullable=False, server_default="0"))
    op.create_index("ix_rental_reservations_affiliate_code", "rental_reservations", ["affiliate_code"])


def downgrade():
    op.drop_index("ix_rental_reservations_affiliate_code", table_name="rental_reservations")
    op.drop_column("rental_reservations", "operator_commission_amount")
    op.drop_column("rental_reservations", "affiliate_commission_amount")
    op.drop_column("rental_reservations", "affiliate_code")
