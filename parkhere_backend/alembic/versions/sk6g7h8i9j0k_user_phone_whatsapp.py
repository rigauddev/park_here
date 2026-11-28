"""store WhatsApp contact consent on users

Revision ID: sk6g7h8i9j0k
Revises: sj5f6g7h8i9j
"""

from alembic import op
import sqlalchemy as sa


revision = "sk6g7h8i9j0k"
down_revision = "sj5f6g7h8i9j"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column(
        "users",
        sa.Column(
            "phone_is_whatsapp",
            sa.Boolean(),
            nullable=False,
            server_default=sa.false(),
        ),
    )


def downgrade():
    op.drop_column("users", "phone_is_whatsapp")
