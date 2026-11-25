from alembic import op
import sqlalchemy as sa

revision = "hk6l7m8n9o0p"
down_revision = "hj5k6l7m8n9o"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column(
        "parking_convenience_orders",
        sa.Column("payment_location", sa.String(20), nullable=True),
    )


def downgrade():
    op.drop_column("parking_convenience_orders", "payment_location")
