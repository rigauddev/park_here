"""Preserve the seller independently of the employee confirming a booking."""
from alembic import op
import sqlalchemy as sa

revision = "ra6b7c8d9e0f"
down_revision = "qz5a6b7c8d9e"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("tourism_reservations", sa.Column("seller_id", sa.String(36)))
    op.create_index("ix_tourism_reservations_seller_id", "tourism_reservations", ["seller_id"])
    op.create_foreign_key("fk_tourism_seller", "tourism_reservations", "users", ["seller_id"], ["id"])


def downgrade():
    op.drop_constraint("fk_tourism_seller", "tourism_reservations", type_="foreignkey")
    op.drop_index("ix_tourism_reservations_seller_id", table_name="tourism_reservations")
    op.drop_column("tourism_reservations", "seller_id")
