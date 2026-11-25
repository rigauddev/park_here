"""Add common partner fields to rental service units."""
from alembic import op
import sqlalchemy as sa

revision = "hp1q2r3s4t5u"
down_revision = "ho0p1q2r3s4t"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("rental_companies", sa.Column("responsible_name", sa.String(160), nullable=True))
    op.add_column("rental_companies", sa.Column("document_type", sa.String(10), nullable=True))
    op.add_column("rental_companies", sa.Column("document_number", sa.String(20), nullable=True))


def downgrade():
    op.drop_column("rental_companies", "document_number")
    op.drop_column("rental_companies", "document_type")
    op.drop_column("rental_companies", "responsible_name")
