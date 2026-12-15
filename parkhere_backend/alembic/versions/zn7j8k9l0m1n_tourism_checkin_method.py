"""configure QR or geolocation validation for tourism boarding"""

from alembic import op
import sqlalchemy as sa


revision = "zn7j8k9l0m1n"
down_revision = "zm7j8k9l0m1n"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column(
        "tourism_units",
        sa.Column("checkin_method", sa.String(length=20), nullable=False, server_default="qr"),
    )


def downgrade():
    op.drop_column("tourism_units", "checkin_method")
