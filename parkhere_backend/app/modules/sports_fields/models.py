from sqlalchemy import Boolean, Column, DateTime, Float, ForeignKey, Integer, String, Text, UniqueConstraint

from app.db.base import BaseModel


class SportsField(BaseModel):
    __tablename__ = "sports_fields"

    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    parking_id = Column(String(36), ForeignKey("parkings.id"), nullable=False, index=True)
    name = Column(String(120), nullable=False)
    field_type = Column(String(40), nullable=False, default="society")
    description = Column(Text, nullable=True)
    capacity = Column(Integer, nullable=False, default=10)
    price_per_hour = Column(Float, nullable=False, default=0)
    is_active = Column(Boolean, nullable=False, default=True)
    is_blocked = Column(Boolean, nullable=False, default=False)


class SportsFieldReservation(BaseModel):
    __tablename__ = "sports_field_reservations"

    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    parking_id = Column(String(36), ForeignKey("parkings.id"), nullable=False, index=True)
    field_id = Column(String(36), ForeignKey("sports_fields.id"), nullable=False, index=True)
    customer_user_id = Column(String(36), ForeignKey("users.id"), nullable=True, index=True)
    created_by_id = Column(String(36), ForeignKey("users.id"), nullable=False)
    starts_at = Column(DateTime(timezone=True), nullable=False, index=True)
    ends_at = Column(DateTime(timezone=True), nullable=False, index=True)
    status = Column(String(20), nullable=False, default="pending")
    payment_status = Column(String(20), nullable=False, default="pending")
    payment_method = Column(String(30), nullable=True)
    total_amount = Column(Float, nullable=False, default=0)
    notes = Column(Text, nullable=True)
    checked_in_at = Column(DateTime(timezone=True), nullable=True)
    checked_out_at = Column(DateTime(timezone=True), nullable=True)
    checked_in_by_id = Column(String(36), ForeignKey("users.id"), nullable=True)
    checked_out_by_id = Column(String(36), ForeignKey("users.id"), nullable=True)
    recurrence_group_id = Column(String(36), nullable=True, index=True)
    recurrence_until = Column(DateTime(timezone=True), nullable=True)


class SportsFieldReview(BaseModel):
    __tablename__ = "sports_field_reviews"
    __table_args__ = (UniqueConstraint("reservation_id", name="uq_sports_field_review_reservation"),)

    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    reservation_id = Column(String(36), ForeignKey("sports_field_reservations.id"), nullable=False, index=True)
    customer_user_id = Column(String(36), ForeignKey("users.id"), nullable=False, index=True)
    service_rating = Column(Integer, nullable=False)
    space_rating = Column(Integer, nullable=False)
    comment = Column(Text, nullable=True)
