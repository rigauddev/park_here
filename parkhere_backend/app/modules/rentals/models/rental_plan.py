from sqlalchemy import Boolean, Column, Float, ForeignKey, Integer, JSON, String, Text
from sqlalchemy.orm import relationship

from app.db.base import BaseModel


class RentalPlan(BaseModel):
    """Commercial plan offered for one rental company."""

    __tablename__ = "rental_plans"

    company_id = Column(String(36), ForeignKey("rental_companies.id"), nullable=False, index=True)
    group_id = Column(String(36), ForeignKey("rental_vehicle_groups.id"), nullable=True, index=True)
    name = Column(String(120), nullable=False)
    description = Column(Text, nullable=True)
    vehicle_type = Column(String(30), nullable=True)
    price_per_day = Column(Float, nullable=False)
    price_per_week = Column(Float, nullable=True)
    price_per_month = Column(Float, nullable=True)
    deposit_amount = Column(Float, nullable=False, default=0)
    included_items = Column(JSON, nullable=True)
    mileage_limit_per_day = Column(Integer, nullable=True)
    # JSON list of selectable protections. Each item contains code, name,
    # description, price_per_day and mandatory. Keeping this on the plan
    # allows each locadora to configure its own coverage without hard-coded
    # prices in the client.
    protection_options = Column(JSON, nullable=True)
    # The partner chooses whether the upfront reservation payment is a
    # percentage of the booking or a fixed amount. The legacy percentage is
    # retained for existing plans and backwards-compatible API clients.
    reservation_fee_mode = Column(String(16), nullable=False, default="percentage")
    reservation_fee_value = Column(Float, nullable=False, default=0)
    reservation_fee_percent = Column(Float, nullable=False, default=0)
    is_active = Column(Boolean, nullable=False, default=True)

    company = relationship("RentalCompany")
