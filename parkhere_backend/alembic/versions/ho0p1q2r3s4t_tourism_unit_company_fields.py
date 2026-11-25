"""Add common partner company fields to tourism units."""
from alembic import op
import sqlalchemy as sa

revision = "ho0p1q2r3s4t"
down_revision = "hn9o0p1q2r3s"
branch_labels = None
depends_on = None


def upgrade():
    columns = [
        ("responsible_name", sa.String(160)), ("document_type", sa.String(10)),
        ("document_number", sa.String(20)), ("address", sa.String(240)),
        ("street", sa.String(160)), ("number", sa.String(20)),
        ("neighborhood", sa.String(120)), ("postal_code", sa.String(12)),
        ("latitude", sa.Float()), ("longitude", sa.Float()),
    ]
    for name, column_type in columns:
        op.add_column("tourism_units", sa.Column(name, column_type, nullable=True))


def downgrade():
    for name in ("longitude", "latitude", "postal_code", "neighborhood", "number", "street", "address", "document_number", "document_type", "responsible_name"):
        op.drop_column("tourism_units", name)
