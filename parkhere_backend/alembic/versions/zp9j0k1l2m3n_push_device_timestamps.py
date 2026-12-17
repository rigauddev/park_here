"""give push device timestamps database defaults"""

from alembic import op
import sqlalchemy as sa


revision = "zp9j0k1l2m3n"
down_revision = "zo8j9k0l1m2n"
branch_labels = None
depends_on = None


def upgrade():
    op.alter_column(
        "push_device_tokens",
        "created_at",
        existing_type=sa.DateTime(timezone=True),
        nullable=False,
        server_default=sa.text("CURRENT_TIMESTAMP"),
    )
    op.alter_column(
        "push_device_tokens",
        "updated_at",
        existing_type=sa.DateTime(timezone=True),
        nullable=False,
        server_default=sa.text("CURRENT_TIMESTAMP"),
    )


def downgrade():
    op.alter_column(
        "push_device_tokens",
        "created_at",
        existing_type=sa.DateTime(timezone=True),
        nullable=False,
        server_default=None,
    )
    op.alter_column(
        "push_device_tokens",
        "updated_at",
        existing_type=sa.DateTime(timezone=True),
        nullable=False,
        server_default=None,
    )
