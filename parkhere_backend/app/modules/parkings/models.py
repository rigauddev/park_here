from sqlalchemy import Boolean, Column, Float, ForeignKey, Integer, String, Text
from sqlalchemy.orm import relationship

from app.db.base import BaseModel


class Parking(BaseModel):
    __tablename__ = "parkings"

    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False)
    name = Column(String(255), nullable=False)
    address = Column(String(255), nullable=False)
    street = Column(String(180), nullable=True)
    number = Column(String(30), nullable=True)
    neighborhood = Column(String(120), nullable=True)
    postal_code = Column(String(9), nullable=True)
    city = Column(String(120), nullable=False, default="Valenca")
    lat = Column(Float, nullable=False)
    lng = Column(Float, nullable=False)
    rating = Column(Float, default=5.0)
    arrival_tolerance_minutes = Column(Integer, nullable=False, default=5)
    checkin_geolocation_required = Column(Boolean, nullable=False, default=True, server_default="1")
    total_spots = Column(Integer, nullable=False, default=0)
    available_spots = Column(Integer, nullable=False, default=0)
    covered_spots = Column(Integer, nullable=False, default=0)
    uncovered_spots = Column(Integer, nullable=False, default=0)
    vip_spots = Column(Integer, nullable=False, default=0)
    large_spots = Column(Integer, nullable=False, default=0)
    bus_spots = Column(Integer, nullable=False, default=0)
    pickup_spots = Column(Integer, nullable=False, default=0)
    moto_home_spots = Column(Integer, nullable=False, default=0)
    blocked_spots = Column(Text, nullable=True)
    first_hour_price = Column(Float, nullable=False, default=0)
    additional_hour_price = Column(Float, nullable=False, default=0)
    daily_price = Column(Float, nullable=False, default=0)
    weekly_price = Column(Float, nullable=False, default=0)
    monthly_price = Column(Float, nullable=False, default=0)
    covered_first_hour_price = Column(Float, nullable=False, default=0)
    covered_additional_hour_price = Column(Float, nullable=False, default=0)
    covered_daily_price = Column(Float, nullable=False, default=0)
    covered_weekly_price = Column(Float, nullable=False, default=0)
    covered_monthly_price = Column(Float, nullable=False, default=0)
    uncovered_first_hour_price = Column(Float, nullable=False, default=0)
    uncovered_additional_hour_price = Column(Float, nullable=False, default=0)
    uncovered_daily_price = Column(Float, nullable=False, default=0)
    uncovered_weekly_price = Column(Float, nullable=False, default=0)
    uncovered_monthly_price = Column(Float, nullable=False, default=0)
    has_covered_area = Column(Boolean, default=False)
    has_vip_spots = Column(Boolean, default=False)
    has_24h_gate = Column(Boolean, default=False)
    has_security_system = Column(Boolean, default=False)
    wants_automatic_access = Column(Boolean, default=False)
    has_automatic_access = Column(Boolean, default=False)
    is_active = Column(Boolean, default=True)
    accepts_guide_affiliates = Column(Boolean, nullable=False, default=False)
    guide_commission_terms = Column(Text, nullable=True)
    category_pricing = Column(Text, nullable=True)
    operating_hours = Column(Text, nullable=True)
    # Scheduling rule is separate from gate access (a 24h gate does not imply
    # that one employee works a 24h shift).
    work_regime = Column(String(30), nullable=False, default="commercial")
    # Module-level rules shared by sports units (one row per matrix/filial).
    sports_approval_mode = Column(String(20), nullable=False, default="recurring")
    sports_allow_split_payment = Column(Boolean, nullable=False, default=True)
    sports_checkin_mode = Column(String(20), nullable=False, default="checkin_checkout")
    sports_min_duration_minutes = Column(Integer, nullable=False, default=60)
    sports_time_increment_minutes = Column(Integer, nullable=False, default=10)
    sports_payment_methods = Column(Text, nullable=False, default='["pix","credit_card","debit_card","cash"]')
    sports_online_payment_enabled = Column(Boolean, nullable=False, default=True)

    services = relationship("ParkingService", back_populates="parking")


class ParkingService(BaseModel):
    __tablename__ = "parking_services"

    parking_id = Column(String(36), ForeignKey("parkings.id"), nullable=False)
    code = Column(String(50), nullable=False)
    name = Column(String(120), nullable=False)
    description = Column(Text, nullable=True)
    price = Column(Float, nullable=False, default=0)
    is_active = Column(Boolean, default=True)

    parking = relationship("Parking", back_populates="services")
