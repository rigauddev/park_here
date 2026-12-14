"""Add optional services for sports reservations."""
from alembic import op
import sqlalchemy as sa

revision = "zl6i7j8k9l0m"
down_revision = "zk5h6j7k8l9m"
branch_labels = None
depends_on = None

def upgrade():
    op.create_table(
        "sports_extra_services",
        sa.Column("tenant_id", sa.String(36), nullable=False),
        sa.Column("parking_id", sa.String(36), nullable=False),
        sa.Column("name", sa.String(120), nullable=False),
        sa.Column("description", sa.Text(), nullable=True),
        sa.Column("pricing_mode", sa.String(20), nullable=False, server_default="fixed"),
        sa.Column("price", sa.Float(), nullable=False, server_default="0"),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("id", sa.String(36), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
        sa.ForeignKeyConstraint(["tenant_id"], ["tenants.id"]),
        sa.ForeignKeyConstraint(["parking_id"], ["parkings.id"]),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_sports_extra_services_tenant_id", "sports_extra_services", ["tenant_id"])
    op.create_index("ix_sports_extra_services_parking_id", "sports_extra_services", ["parking_id"])
    op.add_column("sports_field_reservations", sa.Column("extra_amount", sa.Float(), nullable=False, server_default="0"))
    op.add_column("sports_field_reservations", sa.Column("extras", sa.Text(), nullable=True))

def downgrade():
    op.drop_column("sports_field_reservations", "extras")
    op.drop_column("sports_field_reservations", "extra_amount")
    op.drop_index("ix_sports_extra_services_parking_id", table_name="sports_extra_services")
    op.drop_index("ix_sports_extra_services_tenant_id", table_name="sports_extra_services")
    op.drop_table("sports_extra_services")
