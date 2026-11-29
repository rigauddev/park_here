"""add configuration fields to rental companies

Revision ID: so0j1k2l3m4n
Revises: sn9j0k1l2m3n
"""

from alembic import op
import sqlalchemy as sa


revision = "so0j1k2l3m4n"
down_revision = "sn9j0k1l2m3n"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("rental_companies", sa.Column("settings_json", sa.Text(), nullable=True))
    op.add_column("rental_companies", sa.Column("terms_file_url", sa.String(length=500), nullable=True))


def downgrade():
    op.drop_column("rental_companies", "terms_file_url")
    op.drop_column("rental_companies", "settings_json")
