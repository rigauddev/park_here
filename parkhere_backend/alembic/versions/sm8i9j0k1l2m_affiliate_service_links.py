"""add generic affiliate service links

Revision ID: sm8i9j0k1l2m
Revises: sl7h8i9j0k1l
"""

from alembic import op
import sqlalchemy as sa


revision = "sm8i9j0k1l2m"
down_revision = "sl7h8i9j0k1l"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "affiliate_service_links",
        sa.Column("id", sa.CHAR(length=36), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.text("CURRENT_TIMESTAMP")),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.text("CURRENT_TIMESTAMP")),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("affiliate_user_id", sa.String(length=36), nullable=False),
        sa.Column("partner_tenant_id", sa.String(length=36), nullable=False),
        sa.Column("service_type", sa.String(length=40), nullable=False),
        sa.Column("service_unit_id", sa.String(length=36), nullable=False),
        sa.Column("status", sa.String(length=20), nullable=False),
        sa.Column("commission_type", sa.String(length=20), nullable=False),
        sa.Column("commission_value", sa.String(length=30), nullable=False),
        sa.Column("public_slug", sa.String(length=120), nullable=True),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.ForeignKeyConstraint(["affiliate_user_id"], ["users.id"]),
        sa.ForeignKeyConstraint(["partner_tenant_id"], ["tenants.id"]),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("affiliate_user_id", "service_type", "service_unit_id", name="uq_affiliate_service_link"),
    )
    for field in ("affiliate_user_id", "partner_tenant_id", "service_type", "service_unit_id", "status"):
        op.create_index(f"ix_affiliate_service_links_{field}", "affiliate_service_links", [field])


def downgrade():
    op.drop_table("affiliate_service_links")
