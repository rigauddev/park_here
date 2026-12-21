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
    quantity = Column(Integer, nullable=False, default=1)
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
    extra_amount = Column(Float, nullable=False, default=0)
    extras = Column(Text, nullable=True)
    notes = Column(Text, nullable=True)
    checked_in_at = Column(DateTime(timezone=True), nullable=True)
    checked_out_at = Column(DateTime(timezone=True), nullable=True)
    checked_in_by_id = Column(String(36), ForeignKey("users.id"), nullable=True)
    checked_out_by_id = Column(String(36), ForeignKey("users.id"), nullable=True)
    recurrence_group_id = Column(String(36), nullable=True, index=True)
    recurrence_until = Column(DateTime(timezone=True), nullable=True)


class SportsExtraService(BaseModel):
    """Optional services sold together with a field booking (e.g. barbecue)."""
    __tablename__ = "sports_extra_services"

    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    parking_id = Column(String(36), ForeignKey("parkings.id"), nullable=False, index=True)
    name = Column(String(120), nullable=False)
    description = Column(Text, nullable=True)
    pricing_mode = Column(String(20), nullable=False, default="fixed")
    price = Column(Float, nullable=False, default=0)
    is_active = Column(Boolean, nullable=False, default=True)


class SportsFieldReview(BaseModel):
    __tablename__ = "sports_field_reviews"
    __table_args__ = (UniqueConstraint("reservation_id", name="uq_sports_field_review_reservation"),)

    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    reservation_id = Column(String(36), ForeignKey("sports_field_reservations.id"), nullable=False, index=True)
    customer_user_id = Column(String(36), ForeignKey("users.id"), nullable=False, index=True)
    service_rating = Column(Integer, nullable=False)
    space_rating = Column(Integer, nullable=False)
    comment = Column(Text, nullable=True)


class SportsReservationParticipant(BaseModel):
    __tablename__ = "sports_reservation_participants"
    __table_args__ = (UniqueConstraint("reservation_id", "cpf", name="uq_sports_reservation_participant_cpf"),)

    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    reservation_id = Column(String(36), ForeignKey("sports_field_reservations.id"), nullable=False, index=True)
    user_id = Column(String(36), ForeignKey("users.id"), nullable=True, index=True)
    name = Column(String(255), nullable=False)
    cpf = Column(String(14), nullable=False, index=True)
    email = Column(String(255), nullable=True)
    phone = Column(String(20), nullable=True)
    status = Column(String(30), nullable=False, default="pending_invite")
    payment_status = Column(String(20), nullable=False, default="pending")
    payment_amount = Column(Float, nullable=False, default=0)
    payment_method = Column(String(30), nullable=True)
    payment_transaction_number = Column(String(120), nullable=True)
    notification_message = Column(Text, nullable=True)
    invited_at = Column(DateTime(timezone=True), nullable=True)
    accepted_at = Column(DateTime(timezone=True), nullable=True)


class SportsTeamAssignment(BaseModel):
    __tablename__ = "sports_team_assignments"
    __table_args__ = (UniqueConstraint("reservation_id", "participant_id", name="uq_sports_team_participant"),)

    reservation_id = Column(String(36), ForeignKey("sports_field_reservations.id"), nullable=False, index=True)
    participant_id = Column(String(36), ForeignKey("sports_reservation_participants.id"), nullable=False, index=True)
    team = Column(String(30), nullable=False, default="blue")
    role = Column(String(30), nullable=False, default="player")
    position = Column(String(60), nullable=True)
    is_reserve = Column(Boolean, nullable=False, default=False)


class SportsSkillRating(BaseModel):
    __tablename__ = "sports_skill_ratings"
    __table_args__ = (UniqueConstraint("reservation_id", "evaluator_user_id", "participant_id", "skill_key", name="uq_sports_skill_rating"),)

    reservation_id = Column(String(36), ForeignKey("sports_field_reservations.id"), nullable=False, index=True)
    evaluator_user_id = Column(String(36), ForeignKey("users.id"), nullable=False, index=True)
    participant_id = Column(String(36), ForeignKey("sports_reservation_participants.id"), nullable=False, index=True)
    skill_key = Column(String(60), nullable=False)
    rating = Column(Integer, nullable=False)
