"""Add tourism units, offers and reservations."""
from alembic import op
import sqlalchemy as sa

revision = "hn9o0p1q2r3s"
down_revision = "hm8n9o0p1q2r"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "tourism_units",
        sa.Column("id", sa.CHAR(36), primary_key=True),
        sa.Column("tenant_id", sa.String(36), sa.ForeignKey("tenants.id"), nullable=False, index=True),
        sa.Column("name", sa.String(160), nullable=False),
        sa.Column("description", sa.Text(), nullable=True),
        sa.Column("city", sa.String(120), nullable=True),
        sa.Column("whatsapp_phone", sa.String(30), nullable=True),
        sa.Column("logo_url", sa.String(500), nullable=True),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default="1"),
        sa.Column("accepts_affiliates", sa.Boolean(), nullable=False, server_default="0"),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.create_table(
        "tourism_offers",
        sa.Column("id", sa.CHAR(36), primary_key=True),
        sa.Column("unit_id", sa.String(36), sa.ForeignKey("tourism_units.id"), nullable=False, index=True),
        sa.Column("name", sa.String(160), nullable=False),
        sa.Column("description", sa.Text(), nullable=True),
        sa.Column("price", sa.Float(), nullable=False, server_default="0"),
        sa.Column("duration_minutes", sa.Integer(), nullable=True),
        sa.Column("capacity_per_day", sa.Integer(), nullable=False, server_default="1"),
        sa.Column("photos", sa.Text(), nullable=True),
        sa.Column("questionnaire", sa.Text(), nullable=True),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default="1"),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.create_table(
        "tourism_reservations",
        sa.Column("id", sa.CHAR(36), primary_key=True),
        sa.Column("tenant_id", sa.String(36), sa.ForeignKey("tenants.id"), nullable=False, index=True),
        sa.Column("unit_id", sa.String(36), sa.ForeignKey("tourism_units.id"), nullable=False, index=True),
        sa.Column("offer_id", sa.String(36), sa.ForeignKey("tourism_offers.id"), nullable=False, index=True),
        sa.Column("customer_user_id", sa.String(36), sa.ForeignKey("users.id"), nullable=False, index=True),
        sa.Column("scheduled_date", sa.Date(), nullable=False, index=True),
        sa.Column("party_size", sa.Integer(), nullable=False, server_default="1"),
        sa.Column("answers", sa.Text(), nullable=True),
        sa.Column("agreed_amount", sa.Float(), nullable=False, server_default="0"),
        sa.Column("payment_mode", sa.String(24), nullable=True),
        sa.Column("payment_status", sa.String(24), nullable=False, server_default="pending"),
        sa.Column("status", sa.String(30), nullable=False, server_default="pending_whatsapp"),
        sa.Column("whatsapp_sent_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("confirmed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("confirmed_by_id", sa.String(36), sa.ForeignKey("users.id"), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
    )


def downgrade():
    op.drop_table("tourism_reservations")
    op.drop_table("tourism_offers")
    op.drop_table("tourism_units")
