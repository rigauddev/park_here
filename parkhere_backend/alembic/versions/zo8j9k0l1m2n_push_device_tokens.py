"""store FCM/APNs device registrations"""

from alembic import op
import sqlalchemy as sa


revision = "zo8j9k0l1m2n"
down_revision = "zn7j8k9l0m1n"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "push_device_tokens",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("user_id", sa.String(36), sa.ForeignKey("users.id"), nullable=False),
        sa.Column("tenant_id", sa.String(36), sa.ForeignKey("tenants.id"), nullable=True),
        sa.Column("token", sa.String(512), nullable=False),
        sa.Column("platform", sa.String(24), nullable=False, server_default="unknown"),
        sa.Column("app_version", sa.String(40), nullable=True),
        sa.Column("device_label", sa.String(120), nullable=True),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("last_error", sa.Text(), nullable=True),
        sa.UniqueConstraint("token", name="uq_push_device_tokens_token"),
    )
    op.create_index("ix_push_device_tokens_user_id", "push_device_tokens", ["user_id"])
    op.create_index("ix_push_device_tokens_tenant_id", "push_device_tokens", ["tenant_id"])


def downgrade():
    op.drop_index("ix_push_device_tokens_tenant_id", table_name="push_device_tokens")
    op.drop_index("ix_push_device_tokens_user_id", table_name="push_device_tokens")
    op.drop_table("push_device_tokens")
