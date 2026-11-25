"""Add recurrence metadata for sports reservations."""

from alembic import op
import sqlalchemy as sa

revision = "hj5k6l7m8n9o"
down_revision = "hi4j5k6l7m8n"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("sports_field_reservations", sa.Column("recurrence_group_id", sa.String(36), nullable=True))
    op.add_column("sports_field_reservations", sa.Column("recurrence_until", sa.DateTime(timezone=True), nullable=True))
    op.create_index("ix_sports_field_reservations_recurrence_group_id", "sports_field_reservations", ["recurrence_group_id"])


def downgrade():
    op.drop_index("ix_sports_field_reservations_recurrence_group_id", table_name="sports_field_reservations")
    op.drop_column("sports_field_reservations", "recurrence_until")
    op.drop_column("sports_field_reservations", "recurrence_group_id")
