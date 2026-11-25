"""Configure whether customer parking check-in requires geolocation."""
from alembic import op
import sqlalchemy as sa

revision = "qs8t9u0v1w2x"
down_revision = "qr7s8t9u0v1w"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        "parkings",
        sa.Column(
            "checkin_geolocation_required",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("1"),
        ),
    )


def downgrade() -> None:
    op.drop_column("parkings", "checkin_geolocation_required")
