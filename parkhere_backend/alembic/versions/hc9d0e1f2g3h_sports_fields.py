"""add sports field rental MVP

Revision ID: hc9d0e1f2g3h
Revises: hb8c9d0e1f2g
"""
from alembic import op
import sqlalchemy as sa

revision = "hc9d0e1f2g3h"
down_revision = "hb8c9d0e1f2g"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "sports_fields",
        sa.Column("tenant_id", sa.String(36), nullable=False),
        sa.Column("parking_id", sa.String(36), nullable=False),
        sa.Column("name", sa.String(120), nullable=False),
        sa.Column("field_type", sa.String(40), nullable=False, server_default="society"),
        sa.Column("description", sa.Text(), nullable=True),
        sa.Column("capacity", sa.Integer(), nullable=False, server_default="10"),
        sa.Column("price_per_hour", sa.Float(), nullable=False, server_default="0"),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("is_blocked", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("id", sa.CHAR(36), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
        sa.ForeignKeyConstraint(["tenant_id"], ["tenants.id"]),
        sa.ForeignKeyConstraint(["parking_id"], ["parkings.id"]),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_sports_fields_tenant_id", "sports_fields", ["tenant_id"])
    op.create_index("ix_sports_fields_parking_id", "sports_fields", ["parking_id"])
    op.create_table(
        "sports_field_reservations",
        sa.Column("tenant_id", sa.String(36), nullable=False),
        sa.Column("parking_id", sa.String(36), nullable=False),
        sa.Column("field_id", sa.CHAR(36), nullable=False),
        sa.Column("customer_user_id", sa.CHAR(36), nullable=True),
        sa.Column("created_by_id", sa.CHAR(36), nullable=False),
        sa.Column("starts_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("ends_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("status", sa.String(20), nullable=False, server_default="pending"),
        sa.Column("payment_status", sa.String(20), nullable=False, server_default="pending"),
        sa.Column("total_amount", sa.Float(), nullable=False, server_default="0"),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("id", sa.CHAR(36), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
        sa.ForeignKeyConstraint(["tenant_id"], ["tenants.id"]),
        sa.ForeignKeyConstraint(["parking_id"], ["parkings.id"]),
        sa.ForeignKeyConstraint(["field_id"], ["sports_fields.id"]),
        sa.ForeignKeyConstraint(["customer_user_id"], ["users.id"]),
        sa.ForeignKeyConstraint(["created_by_id"], ["users.id"]),
        sa.PrimaryKeyConstraint("id"),
    )
    for name, column in (
        ("ix_sports_field_reservations_tenant_id", "tenant_id"),
        ("ix_sports_field_reservations_parking_id", "parking_id"),
        ("ix_sports_field_reservations_field_id", "field_id"),
        ("ix_sports_field_reservations_customer_user_id", "customer_user_id"),
        ("ix_sports_field_reservations_starts_at", "starts_at"),
    ):
        op.create_index(name, "sports_field_reservations", [column])


def downgrade() -> None:
    for name in (
        "ix_sports_field_reservations_starts_at",
        "ix_sports_field_reservations_customer_user_id",
        "ix_sports_field_reservations_field_id",
        "ix_sports_field_reservations_parking_id",
        "ix_sports_field_reservations_tenant_id",
    ):
        op.drop_index(name, table_name="sports_field_reservations")
    op.drop_table("sports_field_reservations")
    op.drop_index("ix_sports_fields_parking_id", table_name="sports_fields")
    op.drop_index("ix_sports_fields_tenant_id", table_name="sports_fields")
    op.drop_table("sports_fields")
