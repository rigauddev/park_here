"""Lightweight HR records shared by every partner service module."""
from sqlalchemy import Column, Date, DateTime, Float, ForeignKey, String, Text
from app.db.base import BaseModel


class VacationPlan(BaseModel):
    __tablename__ = "partner_vacation_plans"
    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    operator_id = Column(String(36), ForeignKey("users.id"), nullable=False, index=True)
    start_date = Column(Date, nullable=False)
    end_date = Column(Date, nullable=False)
    status = Column(String(20), nullable=False, default="planned")
    notes = Column(Text, nullable=True)
    created_by = Column(String(36), ForeignKey("users.id"), nullable=False)


class AttendanceRecord(BaseModel):
    __tablename__ = "partner_attendance_records"
    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    operator_id = Column(String(36), ForeignKey("users.id"), nullable=False, index=True)
    service_type = Column(String(40), nullable=False, default="parking")
    service_unit_id = Column(String(36), nullable=True, index=True)
    action = Column(String(20), nullable=False, default="checkin")
    occurred_at = Column(DateTime(timezone=True), nullable=False)
    latitude = Column(Float, nullable=True)
    longitude = Column(Float, nullable=True)
    notes = Column(Text, nullable=True)
