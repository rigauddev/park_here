from sqlalchemy import Column, Float, ForeignKey, String, UniqueConstraint

from app.db.base import BaseModel


class OperatorServiceAssignment(BaseModel):
    """Authorization of an operator for any service unit.

    Parking assignments remain in the legacy table for compatibility; new
    modules use this generic table so tourism/rental units are not forced into
    a parking foreign key.
    """

    __tablename__ = "operator_service_assignments"
    __table_args__ = (UniqueConstraint("operator_id", "service_type", "service_unit_id"),)

    operator_id = Column(String(36), ForeignKey("users.id"), nullable=False, index=True)
    service_type = Column(String(40), nullable=False, index=True)
    service_unit_id = Column(String(36), nullable=False, index=True)
    commission_type = Column(String(20), nullable=True)
    commission_value = Column(Float, nullable=True)
