"""add tourism offer ownership and revenue split snapshots"""
from alembic import op
import sqlalchemy as sa

revision = "aa1b2c3d4e5f"
down_revision = "ze0b1c2d3e4f"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("tourism_offers", sa.Column("provider_type", sa.String(20), nullable=False, server_default="own"))
    op.add_column("tourism_offers", sa.Column("provider_name", sa.String(160), nullable=True))
    op.add_column("tourism_offers", sa.Column("agency_commission_per_person", sa.Float(), nullable=False, server_default="0"))
    op.add_column("tourism_reservations", sa.Column("provider_payout_amount", sa.Float(), nullable=False, server_default="0"))
    op.add_column("tourism_reservations", sa.Column("agency_commission_amount", sa.Float(), nullable=False, server_default="0"))
    # Preserve the financial meaning of existing offers: own offers belong to
    # the agency; partner offers use their configured commission split.
    op.execute(sa.text("""
        UPDATE tourism_reservations r
        JOIN tourism_offers o ON o.id = r.offer_id
        SET r.agency_commission_amount = CASE
              WHEN o.provider_type = 'own' THEN r.agreed_amount
              ELSE LEAST(r.agreed_amount, o.agency_commission_per_person * r.party_size)
            END,
            r.provider_payout_amount = CASE
              WHEN o.provider_type = 'own' THEN 0
              ELSE GREATEST(0, r.agreed_amount - (o.agency_commission_per_person * r.party_size))
            END
    """))


def downgrade():
    op.drop_column("tourism_reservations", "agency_commission_amount")
    op.drop_column("tourism_reservations", "provider_payout_amount")
    op.drop_column("tourism_offers", "agency_commission_per_person")
    op.drop_column("tourism_offers", "provider_name")
    op.drop_column("tourism_offers", "provider_type")
