from sqlalchemy import Boolean, Column, Date, Float, ForeignKey, Integer, String, Text
from app.db.base import BaseModel


class CarWashUnit(BaseModel):
    __tablename__ = "car_wash_units"
    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    parent_unit_id = Column(String(36), nullable=True, index=True)
    name = Column(String(160), nullable=False)
    address = Column(String(240), nullable=True)
    city = Column(String(120), nullable=True, index=True)
    latitude = Column(Float, nullable=True)
    longitude = Column(Float, nullable=True)
    operating_hours = Column(Text, nullable=True)
    is_active = Column(Boolean, nullable=False, default=True)


class CarWashService(BaseModel):
    __tablename__ = "car_wash_services"
    unit_id = Column(String(36), ForeignKey("car_wash_units.id"), nullable=False, index=True)
    name = Column(String(160), nullable=False)
    description = Column(Text, nullable=True)
    small_vehicle_price = Column(Float, nullable=False, default=0)
    medium_vehicle_price = Column(Float, nullable=False, default=0)
    large_vehicle_price = Column(Float, nullable=False, default=0)
    truck_vehicle_price = Column(Float, nullable=False, default=0)
    duration_minutes = Column(Integer, nullable=True)
    is_active = Column(Boolean, nullable=False, default=True)
