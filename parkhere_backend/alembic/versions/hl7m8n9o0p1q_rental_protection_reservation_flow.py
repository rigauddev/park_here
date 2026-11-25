"""Configure rental protections and reservation-fee payment flow."""

from alembic import op
import sqlalchemy as sa

revision = "hl7m8n9o0p1q"
down_revision = "hk6l7m8n9o0p"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("rental_plans", sa.Column("protection_options", sa.JSON(), nullable=True))
    op.add_column("rental_plans", sa.Column("reservation_fee_percent", sa.Float(), nullable=False, server_default="0"))
    for name, typ, default in [
        ("protection_code", sa.String(30), "basic"),
        ("protection_price_per_day", sa.Float(), "0"),
        ("payment_mode", sa.String(24), "full"),
        ("reservation_fee_amount", sa.Float(), "0"),
        ("balance_due_amount", sa.Float(), "0"),
        ("payment_hold_status", sa.String(24), "pending"),
        ("reservation_fee_status", sa.String(24), "pending"),
        ("cancelled_fee_amount", sa.Float(), "0"),
    ]:
        op.add_column("rental_reservations", sa.Column(name, typ, nullable=False, server_default=default))


def downgrade():
    for name in [
        "cancelled_fee_amount", "reservation_fee_status", "payment_hold_status",
        "balance_due_amount", "reservation_fee_amount", "payment_mode",
        "protection_price_per_day", "protection_code",
    ]:
        op.drop_column("rental_reservations", name)
    op.drop_column("rental_plans", "reservation_fee_percent")
    op.drop_column("rental_plans", "protection_options")
