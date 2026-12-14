from sqlalchemy import Boolean, Column, Date, DateTime, ForeignKey, String, Text, UniqueConstraint

from app.db.base import BaseModel


class RentalCustomerProfile(BaseModel):
    """Tenant-scoped rental verification data.

    A CNH and the live capture are collected only for the vehicle-rental
    relationship.  They are deliberately not stored in the generic customer
    profile and are never used for automated facial recognition in the MVP.
    """

    __tablename__ = "rental_customer_profiles"
    __table_args__ = (
        UniqueConstraint("tenant_id", "user_id", name="uq_rental_customer_profile_tenant_user"),
    )

    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    user_id = Column(String(36), ForeignKey("users.id"), nullable=False, index=True)
    cnh_number = Column(String(32), nullable=True)
    cnh_valid_until = Column(Date, nullable=True)
    cnh_document_path = Column(String(500), nullable=True)
    cnh_back_document_path = Column(String(500), nullable=True)
    live_face_photo_path = Column(String(500), nullable=True)
    face_capture_consented_at = Column(DateTime(timezone=True), nullable=True)
    face_capture_purpose = Column(Text, nullable=True)
    is_identity_verified = Column(Boolean, nullable=False, default=False)
    captured_by_id = Column(String(36), ForeignKey("users.id"), nullable=True)
