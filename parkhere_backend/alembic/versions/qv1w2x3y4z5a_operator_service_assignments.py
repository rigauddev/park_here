"""Allow operators to be authorized for non-parking service units."""
from alembic import op
import sqlalchemy as sa

revision = "qv1w2x3y4z5a"
down_revision = "qu0v1w2x3y4z"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "operator_service_assignments",
        sa.Column("id", sa.CHAR(36), primary_key=True),
        sa.Column("operator_id", sa.String(36), sa.ForeignKey("users.id"), nullable=False, index=True),
        sa.Column("service_type", sa.String(40), nullable=False, index=True),
        sa.Column("service_unit_id", sa.String(36), nullable=False, index=True),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
        sa.UniqueConstraint("operator_id", "service_type", "service_unit_id", name="uq_operator_service_assignment"),
    )


def downgrade():
    op.drop_table("operator_service_assignments")
