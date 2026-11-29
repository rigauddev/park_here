import json

from sqlalchemy import Boolean, Column, Float, ForeignKey, String, Text
from sqlalchemy.orm import relationship
from app.db.base import BaseModel

class RentalCompany(BaseModel):
    __tablename__ = "rental_companies"
    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    # Generic parent service unit. It may point to a parking, guide or future
    # service unit; the service_type pair tells the API how to resolve it.
    parent_unit_id = Column(String(36), nullable=True, index=True)
    parent_service_type = Column(String(40), nullable=True)
    # Kept for compatibility with the first migration and parking matrix data.
    parent_parking_id = Column(String(36), ForeignKey("parkings.id"), nullable=True, index=True)
    service_type = Column(String(40), nullable=False, default="vehicle_rental")
    unit_kind = Column(String(20), nullable=False, default="branch")
    name = Column(String(120), nullable=False)
    responsible_name = Column(String(160), nullable=True)
    document_type = Column(String(10), nullable=True)
    document_number = Column(String(20), nullable=True)
    address = Column(String(200), nullable=True)
    city = Column(String(120), nullable=True, index=True)
    latitude = Column(Float, nullable=True)
    longitude = Column(Float, nullable=True)
    cnpj = Column(String(20), nullable=True)
    logo_file_url = Column(String(500), nullable=True)
    # JSON object keyed by weekday; shared operating-hours contract for all modules.
    operating_hours = Column(Text, nullable=True)
    # Configuration owned by the rental service.  Keeping it on the service
    # unit avoids leaking rental-only rules into the generic partner profile.
    settings_json = Column(Text, nullable=True)
    terms_file_url = Column(String(500), nullable=True)
    is_active = Column(Boolean, default=True, nullable=False)
    vehicles = relationship("RentalVehicle", back_populates="company")

    @property
    def settings(self):
        if not self.settings_json:
            return {}
        try:
            value = json.loads(self.settings_json)
        except (TypeError, ValueError):
            return {}
        return value if isinstance(value, dict) else {}
