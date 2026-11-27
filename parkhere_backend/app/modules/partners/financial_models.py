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
    cost_center_id = Column(String(36), ForeignKey("financial_cost_centers.id"), nullable=True, index=True)
    account_id = Column(String(36), ForeignKey("financial_accounts.id"), nullable=True, index=True)
    created_by_id = Column(String(36), ForeignKey("users.id"), nullable=False)
    created_by_name = Column(String(120), nullable=False)
    entry_type = Column(String(20), nullable=False)  # income ou expense
    category = Column(String(80), nullable=False)
    description = Column(String(255), nullable=False)
    amount = Column(Float, nullable=False)
    payment_method = Column(String(30), nullable=False, default="cash")
    # Conta financeira de origem/destino do lançamento (caixa, banco, PIX etc.).
    account_name = Column(String(120), nullable=True)
    entry_date = Column(DateTime(timezone=True), nullable=False)
    status = Column(String(20), nullable=False, default="completed")
    notes = Column(Text, nullable=True)

    cost_center = relationship("FinancialCostCenter")
    account = relationship("FinancialAccount")

