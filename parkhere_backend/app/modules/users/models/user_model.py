from sqlalchemy import Column, String, Boolean, DateTime, Float, Enum, ForeignKey, Text
from sqlalchemy.orm import relationship
from app.db.base import BaseModel
from app.modules.users.models.user_model_role_enum import UserRoleEnum


class User(BaseModel):
    __tablename__ = "users"

    tenant_id = Column(
        String(36),
        ForeignKey("tenants.id"),
        nullable=True  # customer pode ser null
    )

    name = Column(String(255), nullable=False)
    firt_name = Column(String(255), nullable=False)

    email = Column(String(255), nullable=False, unique=True)
    password_hash = Column(String(255), nullable=False)

    # Telefones são identificadores de contato únicos; o backend normaliza
    # números brasileiros antes de persistir para evitar duplicidade por máscara.
    phone = Column(String(20), nullable=True, unique=True)
    # Consentimento explícito para usar este contato também no WhatsApp.
    # O número continua sendo armazenado normalizado, sem máscara.
    phone_is_whatsapp = Column(Boolean, nullable=False, default=False)
    cpf = Column(String(14), nullable=True, unique=True)

    phone_verified = Column(Boolean, default=False)
    email_verified = Column(Boolean, default=False)

    role = Column(
        Enum(UserRoleEnum),
        default=UserRoleEnum.CUSTOMER
    )

    commission_percentage = Column(Float, nullable=True)
    # Compensation configured by the partner manager.  Keep the legacy
    # percentage column for compatibility, while allowing fixed commissions
    # and a monthly salary to feed payroll.
    commission_type = Column(String(20), nullable=False, default="percentage")
    commission_value = Column(Float, nullable=True)
    salary_amount = Column(Float, nullable=True)
    permissions = Column(Text, nullable=True)
    permission_profile_id = Column(String(36), ForeignKey("partner_permission_profiles.id"), nullable=True)

    is_active = Column(Boolean, default=True)
    # Created by a rental attendant: the customer must replace the temporary
    # credential on the first authenticated access.
    must_change_password = Column(Boolean, nullable=False, default=False)
    temporary_password_expires_at = Column(DateTime(timezone=True), nullable=True)
    # Some support/back-office users can operate without opening a shift.
    requires_shift = Column(Boolean, nullable=False, default=True)
    deactivation_reason = Column(Text, nullable=True)

    tenant = relationship("Tenant")
