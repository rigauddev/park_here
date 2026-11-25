"""Add tourism commission configuration and reservation snapshots."""
from alembic import op
import sqlalchemy as sa

revision = "qw2x3y4z5a6b"
down_revision = "qv1w2x3y4z5a"
branch_labels = None
depends_on = None


def upgrade():
    for name, default in (
        ("affiliate_commission_type", "percentage"),
        ("operator_commission_type", "percentage"),
    ):
        op.add_column("tourism_units", sa.Column(name, sa.String(20), nullable=False, server_default=default))
    for name in ("affiliate_commission_value", "operator_commission_value"):
        op.add_column("tourism_units", sa.Column(name, sa.Float(), nullable=False, server_default="0"))
    op.add_column("tourism_reservations", sa.Column("affiliate_code", sa.String(40), nullable=True, index=True))
    op.add_column("tourism_reservations", sa.Column("affiliate_commission_amount", sa.Float(), nullable=False, server_default="0"))
    op.add_column("tourism_reservations", sa.Column("operator_commission_amount", sa.Float(), nullable=False, server_default="0"))


def downgrade():
    for name in ("operator_commission_amount", "affiliate_commission_amount", "affiliate_code"):
        op.drop_column("tourism_reservations", name)
    for name in ("operator_commission_value", "operator_commission_type", "affiliate_commission_value", "affiliate_commission_type"):
        op.drop_column("tourism_units", name)
