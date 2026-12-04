"""persist tourism financial recognition mode and amount"""
from alembic import op
import sqlalchemy as sa

revision = "ac3d4e5f6a7b"
down_revision = "ab2c3d4e5f6a"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column(
        "tourism_reservations",
        sa.Column("financial_received_amount", sa.Float(), nullable=False, server_default="0"),
    )
    op.add_column(
        "tourism_reservations",
        sa.Column("financial_recognition_mode", sa.String(24), nullable=False, server_default="manual_gross"),
    )


def downgrade():
    op.drop_column("tourism_reservations", "financial_recognition_mode")
    op.drop_column("tourism_reservations", "financial_received_amount")
