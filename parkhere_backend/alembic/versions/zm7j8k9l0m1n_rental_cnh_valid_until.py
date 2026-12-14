"""store the declared expiration date of a rental customer's CNH"""

from alembic import op
import sqlalchemy as sa


revision = "zm7j8k9l0m1n"
down_revision = "zl6i7j8k9l0m"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column(
        "rental_customer_profiles",
        sa.Column("cnh_valid_until", sa.Date(), nullable=True),
    )


def downgrade():
    op.drop_column("rental_customer_profiles", "cnh_valid_until")
