"""add tenant scoped rental customer verification

Revision ID: sq2r3s4t5u6v
Revises: sp1k2l3m4n5o
"""

from alembic import op
import sqlalchemy as sa


revision = "sq2r3s4t5u6v"
down_revision = "sp1k2l3m4n5o"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column(
        "users",
        sa.Column("must_change_password", sa.Boolean(), nullable=False, server_default=sa.false()),
    )
    op.add_column(
        "users",
        sa.Column("temporary_password_expires_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.add_column(
        "rental_contracts",
        sa.Column("partner_terms_file_url", sa.String(length=500), nullable=True),
    )
    op.create_table(
        "rental_customer_profiles",
        sa.Column("id", sa.CHAR(length=36), primary_key=True),
        sa.Column("tenant_id", sa.String(length=36), sa.ForeignKey("tenants.id"), nullable=False),
        sa.Column("user_id", sa.String(length=36), sa.ForeignKey("users.id"), nullable=False),
        sa.Column("cnh_number", sa.String(length=32), nullable=True),
        sa.Column("cnh_document_path", sa.String(length=500), nullable=True),
        sa.Column("live_face_photo_path", sa.String(length=500), nullable=True),
        sa.Column("face_capture_consented_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("face_capture_purpose", sa.Text(), nullable=True),
        sa.Column("is_identity_verified", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("captured_by_id", sa.String(length=36), sa.ForeignKey("users.id"), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
        sa.UniqueConstraint("tenant_id", "user_id", name="uq_rental_customer_profile_tenant_user"),
    )
    op.create_index("ix_rental_customer_profiles_tenant_id", "rental_customer_profiles", ["tenant_id"])
    op.create_index("ix_rental_customer_profiles_user_id", "rental_customer_profiles", ["user_id"])


def downgrade():
    op.drop_index("ix_rental_customer_profiles_user_id", table_name="rental_customer_profiles")
    op.drop_index("ix_rental_customer_profiles_tenant_id", table_name="rental_customer_profiles")
    op.drop_table("rental_customer_profiles")
    op.drop_column("rental_contracts", "partner_terms_file_url")
    op.drop_column("users", "temporary_password_expires_at")
    op.drop_column("users", "must_change_password")
