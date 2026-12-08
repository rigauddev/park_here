from sqlalchemy import Column, ForeignKey, String, Text, UniqueConstraint

from app.db.base import BaseModel


class AffiliateServiceLink(BaseModel):
    """Approval and commission contract between an affiliate and one service.

    The relationship deliberately targets a generic service type/unit pair. It
    lets an affiliate promote tourism, parking, rental and future modules
    without borrowing a guide or parking-specific identity.
    """

    __tablename__ = "affiliate_service_links"
    __table_args__ = (
        UniqueConstraint(
            "affiliate_user_id",
            "service_type",
            "service_unit_id",
            name="uq_affiliate_service_link",
        ),
    )

    affiliate_user_id = Column(String(36), ForeignKey("users.id"), nullable=False, index=True)
    partner_tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    service_type = Column(String(40), nullable=False, index=True)
    service_unit_id = Column(String(36), nullable=False, index=True)
    # Optional offer-level target. The relationship remains valid for the
    # whole module when null, while tourism links can point directly to one
    # published offer for deterministic attribution.
    offer_id = Column(String(36), nullable=True, index=True)
    status = Column(String(20), nullable=False, default="pending", index=True)
    commission_type = Column(String(20), nullable=False, default="percentage")
    commission_value = Column(String(30), nullable=False, default="0")
    public_slug = Column(String(120), nullable=True)
    notes = Column(Text, nullable=True)
