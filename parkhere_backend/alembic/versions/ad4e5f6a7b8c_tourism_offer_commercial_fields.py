"""add explicit tourism offer commercial fields"""
from alembic import op
import sqlalchemy as sa

revision = "ad4e5f6a7b8c"
down_revision = "ac3d4e5f6a7b"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("tourism_offers", sa.Column("partner_cost_per_person", sa.Float(), nullable=True))
    op.add_column("tourism_offers", sa.Column("passage_price", sa.Float(), nullable=True))
    op.add_column("tourism_offers", sa.Column("transfer_price", sa.Float(), nullable=True))
    op.add_column("tourism_offers", sa.Column("attraction_price", sa.Float(), nullable=True))
    op.add_column("tourism_offers", sa.Column("passage_qr_payload", sa.Text(), nullable=True))


def downgrade():
    op.drop_column("tourism_offers", "passage_qr_payload")
    op.drop_column("tourism_offers", "attraction_price")
    op.drop_column("tourism_offers", "transfer_price")
    op.drop_column("tourism_offers", "passage_price")
    op.drop_column("tourism_offers", "partner_cost_per_person")
