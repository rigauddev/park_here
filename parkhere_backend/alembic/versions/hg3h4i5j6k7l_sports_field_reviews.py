"""add customer review after sports field checkout

Revision ID: hg3h4i5j6k7l
Revises: hf2g3h4i5j6k
"""
from alembic import op
import sqlalchemy as sa


revision = "hg3h4i5j6k7l"
down_revision = "hf2g3h4i5j6k"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "sports_field_reviews",
        sa.Column("tenant_id", sa.String(36), nullable=False),
        sa.Column("reservation_id", sa.CHAR(36), nullable=False),
        sa.Column("customer_user_id", sa.CHAR(36), nullable=False),
        sa.Column("service_rating", sa.Integer(), nullable=False),
        sa.Column("space_rating", sa.Integer(), nullable=False),
        sa.Column("comment", sa.Text(), nullable=True),
        sa.Column("id", sa.CHAR(36), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
        sa.ForeignKeyConstraint(["tenant_id"], ["tenants.id"]),
        sa.ForeignKeyConstraint(["reservation_id"], ["sports_field_reservations.id"]),
        sa.ForeignKeyConstraint(["customer_user_id"], ["users.id"]),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("reservation_id", name="uq_sports_field_review_reservation"),
    )
    op.create_index("ix_sports_field_reviews_tenant_id", "sports_field_reviews", ["tenant_id"])
    op.create_index("ix_sports_field_reviews_reservation_id", "sports_field_reviews", ["reservation_id"])
    op.create_index("ix_sports_field_reviews_customer_user_id", "sports_field_reviews", ["customer_user_id"])


def downgrade() -> None:
    op.drop_index("ix_sports_field_reviews_customer_user_id", table_name="sports_field_reviews")
    op.drop_index("ix_sports_field_reviews_reservation_id", table_name="sports_field_reviews")
    op.drop_index("ix_sports_field_reviews_tenant_id", table_name="sports_field_reviews")
    op.drop_table("sports_field_reviews")
