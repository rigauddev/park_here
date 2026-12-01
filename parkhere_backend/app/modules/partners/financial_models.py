from sqlalchemy import Boolean, Column, DateTime, Float, ForeignKey, String, Text
from sqlalchemy.orm import relationship

from app.db.base import BaseModel


class FinancialCostCenter(BaseModel):
    __tablename__ = "financial_cost_centers"

    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    parking_id = Column(String(36), ForeignKey("parkings.id"), nullable=True, index=True)
    # Generic service linkage; parking_id is retained for backward
    # compatibility with the original parking financial screens.
    service_type = Column(String(40), nullable=True, index=True)
    service_unit_id = Column(String(36), nullable=True, index=True)
    name = Column(String(120), nullable=False)
    code = Column(String(30), nullable=True)
    type = Column(String(30), nullable=False, default="both")  # expense, revenue, both
    is_active = Column(Boolean, nullable=False, default=True)


class FinancialAccount(BaseModel):
    """A real destination/source for the partner's cash movements.

    Reservation revenue remains an operational source of truth in each service
    module.  This ledger is for the account where a confirmed cash movement is
    received or paid (cash drawer, bank account, PIX wallet, etc.).
    """

    __tablename__ = "financial_accounts"

    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    service_type = Column(String(40), nullable=True, index=True)
    service_unit_id = Column(String(36), nullable=True, index=True)
    name = Column(String(120), nullable=False)
    account_type = Column(String(30), nullable=False, default="bank")
    opening_balance = Column(Float, nullable=False, default=0)
    is_active = Column(Boolean, nullable=False, default=True)


class FinancialEntry(BaseModel):
    __tablename__ = "financial_entries"

    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    parking_id = Column(String(36), ForeignKey("parkings.id"), nullable=True, index=True)
    # Generic service linkage exists in the database since the Finance Pro
    # migration.  Keeping it on the ORM model is required so manual entries,
    # payroll and reports can remain scoped to a service unit.
    service_type = Column(String(40), nullable=True, index=True)
    service_unit_id = Column(String(36), nullable=True, index=True)
    cost_center_id = Column(String(36), ForeignKey("financial_cost_centers.id"), nullable=True, index=True)
    account_id = Column(String(36), ForeignKey("financial_accounts.id"), nullable=True, index=True)
    created_by_id = Column(String(36), ForeignKey("users.id"), nullable=False)
    created_by_name = Column(String(120), nullable=False)
    # Optional employee/operator responsible for a payroll or staff expense.
    # Kept nullable so historical and non-personal entries remain compatible.
    employee_id = Column(String(36), ForeignKey("users.id"), nullable=True, index=True)
    employee_name = Column(String(160), nullable=True)
    entry_type = Column(String(20), nullable=False)  # income ou expense
    category = Column(String(80), nullable=False)
    description = Column(String(255), nullable=False)
    amount = Column(Float, nullable=False)
    payment_method = Column(String(30), nullable=False, default="cash")
    # Conta financeira de origem/destino do lançamento (caixa, banco, PIX etc.).
    account_name = Column(String(120), nullable=True)
    # A payroll record creates exactly one ledger expense once it is paid.
    # Keeping this link prevents duplicate cash-book entries when the payroll
    # screen is retried after a network interruption.
    payroll_record_id = Column(String(36), nullable=True, unique=True, index=True)
    entry_date = Column(DateTime(timezone=True), nullable=False)
    status = Column(String(20), nullable=False, default="completed")
    notes = Column(Text, nullable=True)

    cost_center = relationship("FinancialCostCenter")
    account = relationship("FinancialAccount")


class FinancialPayrollRecord(BaseModel):
    """Partner payroll by competence, independent from reservation revenue.

    Payroll is intentionally recorded as a separate, auditable source.  It
    becomes a financial expense only when the manager marks it as paid, so a
    draft/payable payroll never distorts the cash book or Finance Pro totals.
    """

    __tablename__ = "financial_payroll_records"

    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    employee_id = Column(String(36), ForeignKey("users.id"), nullable=True, index=True)
    employee_name = Column(String(160), nullable=False)
    competence = Column(String(7), nullable=False, index=True)  # YYYY-MM
    gross_amount = Column(Float, nullable=False)
    discounts_amount = Column(Float, nullable=False, default=0)
    net_amount = Column(Float, nullable=False)
    due_date = Column(DateTime(timezone=True), nullable=False)
    paid_at = Column(DateTime(timezone=True), nullable=True)
    status = Column(String(20), nullable=False, default="pending")  # pending, paid, cancelled
    account_id = Column(String(36), ForeignKey("financial_accounts.id"), nullable=False, index=True)
    cost_center_id = Column(String(36), ForeignKey("financial_cost_centers.id"), nullable=True, index=True)
    service_type = Column(String(40), nullable=True, index=True)
    service_unit_id = Column(String(36), nullable=True, index=True)
    financial_entry_id = Column(String(36), ForeignKey("financial_entries.id"), nullable=True, unique=True)
    notes = Column(Text, nullable=True)

    account = relationship("FinancialAccount", foreign_keys=[account_id])
    cost_center = relationship("FinancialCostCenter", foreign_keys=[cost_center_id])

