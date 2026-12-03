from sqlalchemy import Column, DateTime, Float, ForeignKey, Integer, String, Text
from sqlalchemy.orm import relationship
from app.db.base import BaseModel

class RentalReservation(BaseModel):
    __tablename__ = "rental_reservations"
    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    user_id = Column(String(36), ForeignKey("users.id"), nullable=False, index=True)
    company_id = Column(String(36), ForeignKey("rental_companies.id"), nullable=False, index=True)
    vehicle_id = Column(String(36), ForeignKey("rental_vehicles.id"), nullable=False, index=True)
    plan_id = Column(String(36), ForeignKey("rental_plans.id"), nullable=True, index=True)
    start_date = Column(DateTime(timezone=True), nullable=False)
    end_date = Column(DateTime(timezone=True), nullable=False)
    total_price = Column(Float, nullable=False)
    # Price snapshot: the customer fee is added to the amount paid by the
    # customer, while the establishment fee is withheld from the partner
    # payout. Both values are frozen when the reservation is created.
    base_amount = Column(Float, nullable=False, default=0)
    customer_fee_amount = Column(Float, nullable=False, default=0)
    establishment_fee_amount = Column(Float, nullable=False, default=0)
    platform_fee_amount = Column(Float, nullable=False, default=0)
    final_total = Column(Float, nullable=False, default=0)
    platform_fee_snapshot = Column(Text, nullable=True)
    status = Column(String(24), nullable=False, default="pending")
    # Commercial approval is independent from payment and from the physical
    # vehicle state.  It lets each locadora choose automatic or manual review.
    approval_status = Column(String(24), nullable=False, default="approved")
    approval_mode_snapshot = Column(String(24), nullable=False, default="automatic")
    payment_status = Column(String(32), nullable=False, default="pending")
    payment_method = Column(String(30), nullable=True)
    # Amount actually received at the terminal/cashier.  It may differ from
    # the reservation total when the operator adds a card-machine surcharge.
    payment_surcharge_percent = Column(Float, nullable=False, default=0)
    payment_surcharge_amount = Column(Float, nullable=False, default=0)
    payment_installments = Column(Integer, nullable=False, default=1)
    payment_installment_amount = Column(Float, nullable=False, default=0)
    payment_total_amount = Column(Float, nullable=False, default=0)
    extras = Column(Text, nullable=True)
    km_start = Column(Integer, nullable=True)
    km_end = Column(Integer, nullable=True)
    protection_code = Column(String(30), nullable=False, default="basic")
    protection_price_per_day = Column(Float, nullable=False, default=0)
    payment_mode = Column(String(24), nullable=False, default="full")
    reservation_fee_amount = Column(Float, nullable=False, default=0)
    balance_due_amount = Column(Float, nullable=False, default=0)
    payment_hold_status = Column(String(24), nullable=False, default="pending")
    reservation_fee_status = Column(String(24), nullable=False, default="pending")
    cancelled_fee_amount = Column(Float, nullable=False, default=0)
    # Frozen at booking time so later commission changes never rewrite the
    # financial history of an existing rental.
    affiliate_code = Column(String(80), nullable=True, index=True)
    affiliate_commission_amount = Column(Float, nullable=False, default=0)
    operator_commission_amount = Column(Float, nullable=False, default=0)
    company = relationship("RentalCompany")
    vehicle = relationship("RentalVehicle")
    user = relationship("User", foreign_keys=[user_id])
    plan = relationship("RentalPlan")
    checkin = relationship("RentalCheckin", back_populates="reservation", uselist=False)
    checkout = relationship("RentalCheckout", back_populates="reservation", uselist=False)

    @property
    def vehicle_name(self):
        if self.vehicle is None:
            return None
        return " ".join(part for part in (self.vehicle.brand, self.vehicle.model) if part)

    @property
    def company_name(self):
        return self.company.name if self.company is not None else None

    @property
    def customer_name(self):
        return self.user.name if self.user is not None else None

    @property
    def customer_cpf(self):
        return self.user.cpf if self.user is not None else None

    @property
    def customer_email(self):
        return self.user.email if self.user is not None else None

    @property
    def customer_phone(self):
        return self.user.phone if self.user is not None else None
