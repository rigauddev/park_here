import base64
import binascii
import json
import re
import shutil
from uuid import uuid4
from datetime import date, datetime, timedelta
from math import ceil
from zoneinfo import ZoneInfo

from fastapi import APIRouter, Depends, File, HTTPException, Query, UploadFile
from pathlib import Path
from pydantic import BaseModel, Field, field_validator
from sqlalchemy import delete, select, or_
from sqlalchemy import func
from sqlalchemy.orm import aliased
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.dependencies import get_current_user
from app.core.database import get_db
from app.core.email_service import EmailService
from app.core.security import hash_password
from app.modules.auth.auth_service import AuthService
from app.modules.auth.schemas import PartnerSignupRequest
from app.modules.customer_assets.models import Vehicle
from app.modules.parkings.models import Parking, ParkingService
from app.modules.parkings.convenience_models import ParkingConvenienceSale
from app.modules.parkings.schemas import (
    ParkingManagementRequest,
    ParkingManagementResponse,
)
from app.modules.parkings.service import ParkingManagementService
from app.modules.partners.models import PartnerProfile
from app.modules.partners.guide_models import GuideParkingLink, GuideReview
from app.modules.partners.affiliate_models import AffiliateServiceLink
from app.modules.partners.guide_service_models import GuideService
from app.modules.partners.operator_assignment_models import OperatorParkingAssignment, OperatorWorkShift
from app.modules.partners.operator_service_assignment_models import OperatorServiceAssignment
from app.modules.partners.cash_session_models import PartnerCashSession, PartnerCashBleed
from app.modules.partners.financial_models import (
    FinancialAccount,
    FinancialCostCenter,
    FinancialEntry,
    FinancialPayrollRecord,
)
from app.modules.partners.permission_profile_models import PartnerPermissionProfile
from app.modules.partners.work_schedule_models import OperatorWorkProfile, OperatorScheduleHistory
from app.modules.partners.hr_models import AttendanceRecord, VacationPlan
from app.modules.partners.operator_package_models import OperatorPackageRequest
from app.modules.platform_fees.models import PartnerFeatureEntitlement, PartnerFeatureRequest, PlatformFee
from app.modules.platform_fees.models import AdminAuditLog
from app.modules.platform_fees.feature_catalog import feature_by_key, features_for_service_type
from app.modules.tenants.models.tenant_models import Tenant
from app.modules.partners.document_models import PartnerDocument
from app.modules.rentals.models import RentalCompany, RentalReservation
from app.modules.car_wash.models import CarWashUnit
from app.modules.sports_fields.models import SportsField, SportsFieldReservation
from app.modules.tourism.models import TourismOffer, TourismReservation, TourismUnit
from app.modules.payments.models import PartnerPaymentAccount, PartnerFeeDebt, PartnerFeeSettlement, PaymentTransaction
from app.modules.reservations.service import (
    calculate_checkout_excess,
    expire_parking_reservations,
    physical_spot_type,
    _utc_iso,
)
from app.modules.reservations.models import Reservation
from app.modules.users.models.user_model import User
from app.modules.users.models.user_model_role_enum import UserRoleEnum

router = APIRouter(prefix="/partners", tags=["Partners"])


async def _require_affiliate_account(
    db: AsyncSession, current_user: User
) -> PartnerProfile:
    """Guard affiliate-only endpoints without treating affiliates as guides."""
    profile = await db.scalar(
        select(PartnerProfile).where(
            PartnerProfile.tenant_id == current_user.tenant_id
        )
    )
    if profile is None or profile.service_type != "affiliate":
        raise HTTPException(status_code=403, detail="Affiliate account required")
    return profile


def _parse_financial_range_value(value: str, *, is_end: bool = False) -> datetime:
    """Parse a finance date filter without dropping transactions from its last day.

    The Flutter filters send calendar dates (``YYYY-MM-DD``). Python parses
    those values at midnight, which previously made an end date silently omit
    every reservation and ledger entry created later that same day.
    """
    normalized = value.replace("Z", "")
    parsed = datetime.fromisoformat(normalized)
    if is_end and len(normalized) == 10:
        return parsed + timedelta(days=1) - timedelta(microseconds=1)
    return parsed


class VacationPlanInput(BaseModel):
    operator_id: str
    start_date: date
    end_date: date
    notes: str | None = None


class AttendanceInput(BaseModel):
    operator_id: str | None = None
    service_type: str = "parking"
    service_unit_id: str | None = None
    action: str = Field(default="checkin", pattern=r"^(checkin|checkout)$")
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)
    notes: str | None = None


class AffiliateApprovalInput(BaseModel):
    commission_type: str = Field(default='percentage', pattern=r'^(percentage|fixed)$')
    commission_value: float = Field(default=0, ge=0)


def _hr_manager(user: User) -> bool:
    return user.role in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN}


@router.get("/hr/vacation-plans")
async def list_vacation_plans(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_partner_user(current_user)
    stmt = select(VacationPlan).where(VacationPlan.tenant_id == current_user.tenant_id)
    if current_user.role == UserRoleEnum.OPERATOR:
        stmt = stmt.where(VacationPlan.operator_id == current_user.id)
    rows = (await db.scalars(stmt.order_by(VacationPlan.start_date))).all()
    return [{
        "id": row.id, "operator_id": row.operator_id,
        "start_date": row.start_date.isoformat(), "end_date": row.end_date.isoformat(),
        "status": row.status, "notes": row.notes,
    } for row in rows]


@router.post("/hr/vacation-plans", status_code=201)
async def create_vacation_plan(
    data: VacationPlanInput,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    if not _hr_manager(current_user):
        raise HTTPException(status_code=403, detail="Somente o gestor pode criar planos de férias")
    if data.end_date < data.start_date:
        raise HTTPException(status_code=422, detail="A data final deve ser posterior à inicial")
    operator = await db.scalar(select(User).where(
        User.id == data.operator_id, User.tenant_id == current_user.tenant_id,
    ))
    if operator is None:
        raise HTTPException(status_code=404, detail="Operador não encontrado no parceiro")
    conflict = await db.scalar(select(VacationPlan).where(
        VacationPlan.operator_id == data.operator_id,
        VacationPlan.status == "planned",
        VacationPlan.start_date <= data.end_date,
        VacationPlan.end_date >= data.start_date,
    ))
    if conflict:
        raise HTTPException(status_code=409, detail="Já existe férias planejadas neste período")
    row = VacationPlan(tenant_id=current_user.tenant_id, created_by=current_user.id, **data.model_dump())
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return {"id": row.id, "operator_id": row.operator_id, "start_date": row.start_date.isoformat(),
            "end_date": row.end_date.isoformat(), "status": row.status, "notes": row.notes}


@router.get("/hr/attendance")
async def list_attendance(
    operator_id: str | None = Query(default=None),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_partner_user(current_user)
    target = operator_id if _hr_manager(current_user) and operator_id else current_user.id
    rows = (await db.scalars(select(AttendanceRecord).where(
        AttendanceRecord.tenant_id == current_user.tenant_id,
        AttendanceRecord.operator_id == target,
    ).order_by(AttendanceRecord.occurred_at.desc()).limit(200))).all()
    return [{"id": row.id, "operator_id": row.operator_id, "service_type": row.service_type,
             "service_unit_id": row.service_unit_id, "action": row.action,
             "occurred_at": row.occurred_at.isoformat(), "latitude": row.latitude,
             "longitude": row.longitude, "notes": row.notes} for row in rows]


@router.post("/hr/attendance", status_code=201)
async def register_attendance(
    data: AttendanceInput,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_partner_user(current_user)
    target = data.operator_id if _hr_manager(current_user) and data.operator_id else current_user.id
    if target != current_user.id and not _hr_manager(current_user):
        raise HTTPException(status_code=403, detail="Sem permissão para registrar ponto de outro usuário")
    operator = await db.scalar(select(User).where(User.id == target, User.tenant_id == current_user.tenant_id))
    if operator is None:
        raise HTTPException(status_code=404, detail="Operador não encontrado no parceiro")
    row = AttendanceRecord(tenant_id=current_user.tenant_id, operator_id=target,
                           service_type=data.service_type, service_unit_id=data.service_unit_id,
                           action=data.action, occurred_at=datetime.now(ZoneInfo("America/Sao_Paulo")),
                           latitude=data.latitude, longitude=data.longitude, notes=data.notes)
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return {"id": row.id, "operator_id": row.operator_id, "action": row.action,
            "occurred_at": row.occurred_at.isoformat(), "message": "Ponto registrado com sucesso"}

PARTNER_DOCUMENT_TYPES = {
    'alvara',
    'rg',
    'cnh',
    'rg_front',
    'rg_back',
    'cnh_front',
    'cnh_back',
    'insurance_policy',
}
PARTNER_DOCUMENT_EXTENSIONS = {'.pdf', '.jpg', '.jpeg', '.png'}

FREE_OPERATOR_LIMIT = 2
OPERATOR_PERMISSION_LABELS = {
    "cash.view": "Visualizar caixa e movimentações do turno",
    "cash.manage": "Abrir e fechar caixa e turno",
    "parking_map.view": "Ver patio de vagas",
    "parking_map.edit": "Editar disponibilidade das vagas",
    "reservations.view": "Ver reservas recebidas",
    "reservations.create": "Criar reserva operacional",
    "reservations.edit": "Editar reservas",
    "tourism.reservations.edit_amount": "Editar valor de reserva turística dentro do desconto permitido",
    "reservations.delete": "Excluir/cancelar reservas",
    "reservations.cancel_own": "Cancelar reservas criadas pelo operador",
    "checkin.own": "Realizar check-in de reservas criadas pelo operador",
    "checkout.own": "Realizar checkout de reservas criadas pelo operador",
    "payments.receive": "Receber pagamento no local",
    "convenience.view": "Visualizar conveniência",
    "convenience.sell": "Operar caixa e PDV da conveniência",
    "convenience.sales.cancel": "Cancelar vendas no PDV da conveniência",
    "convenience.discount": "Conceder descontos em produtos no PDV",
    "convenience.edit": "Cadastrar e editar produtos",
    "convenience.delete": "Excluir produtos",
}
# Alterar valor comercial é excepcional e começa desabilitado para operador.
DEFAULT_OPERATOR_PERMISSIONS = [
    permission for permission in OPERATOR_PERMISSION_LABELS
    if permission != "tourism.reservations.edit_amount"
]
OWNER_PERMISSIONS = [
    "partner.company.manage",
    "partner.users.manage",
    "partner.pricing.manage",
    *DEFAULT_OPERATOR_PERMISSIONS,
]


def _payment_terms(item: PartnerFeatureEntitlement | None) -> dict:
    defaults = {
        'monthly': {'minimum_months': 6, 'installments': 1, 'discounts': {}},
        'annual': {'minimum_months': 12, 'installments': 1, 'discounts': {}},
    }
    try:
        raw = json.loads(item.payment_terms or '{}') if item else {}
    except json.JSONDecodeError:
        raw = {}
    result = {}
    for period, default in defaults.items():
        value = raw.get(period) or {}
        result[period] = {
            'minimum_months': max(int(value.get('minimum_months', default['minimum_months'])), default['minimum_months'] if period == 'monthly' else 12),
            'installments': max(1, int(value.get('installments', 1))),
            'discounts': {str(k): float(v) for k, v in (value.get('discounts') or {}).items()},
        }
    return result


def _partner_audit(db: AsyncSession, actor: User, action: str, target_type: str, target_id: str, before: dict | None, after: dict | None):
    db.add(AdminAuditLog(
        actor_id=actor.id, tenant_id=actor.tenant_id, action=action,
        target_type=target_type, target_id=target_id,
        details=json.dumps({'before': before, 'after': after}, ensure_ascii=False, default=str),
    ))


class PartnerOperatorCreateRequest(BaseModel):
    name: str
    email: str
    phone: str | None = None
    cpf: str | None = None
    password: str
    accepted_terms: bool
    permissions: list[str] | None = None
    requires_shift: bool = True
    commission_type: str = Field(default="percentage", pattern="^(percentage|fixed)$")
    commission_value: float | None = Field(default=None, ge=0)
    salary_amount: float | None = Field(default=None, ge=0)

    @field_validator("cpf")
    @classmethod
    def normalize_cpf(cls, value: str | None) -> str | None:
        if value is None or not value.strip():
            return None
        digits = re.sub(r"\D", "", value)
        if len(digits) != 11 or len(set(digits)) == 1:
            raise ValueError("CPF inválido")
        return digits


class PartnerManagerCreateRequest(BaseModel):
    name: str
    email: str
    phone: str | None = None
    cpf: str | None = None
    password: str
    accepted_terms: bool

    @field_validator("cpf")
    @classmethod
    def normalize_cpf(cls, value: str | None) -> str | None:
        if value is None or not value.strip():
            return None
        digits = re.sub(r"\D", "", value)
        if len(digits) != 11 or len(set(digits)) == 1:
            raise ValueError("CPF inválido")
        return digits


class UserActivationRequest(BaseModel):
    is_active: bool

class OperatorPackageRequestCreate(BaseModel):
    quantity: int
    package_type: str = "individual"
    amount: float = 0

class OperatorParkingAssignmentRequest(BaseModel):
    parking_ids: list[str]

class OperatorServiceUnitAssignment(BaseModel):
    service_type: str = Field(min_length=2, max_length=40)
    service_unit_id: str

class OperatorServiceAssignmentRequest(BaseModel):
    service_units: list[OperatorServiceUnitAssignment] = Field(default_factory=list)

class PermissionProfileRequest(BaseModel):
    name: str = Field(min_length=2, max_length=100)
    permissions: list[str] = Field(default_factory=list)

class OperatorPermissionProfileRequest(BaseModel):
    profile_id: str | None = None
    permissions: list[str] | None = None

class OperatorShiftRequest(BaseModel):
    operator_id: str | None = None
    parking_id: str | None = None
    rental_company_id: str | None = None
    tourism_unit_id: str | None = None
    service_type: str = 'parking'
    starts_at: datetime
    ends_at: datetime

class OperatorShiftUpdateRequest(BaseModel):
    operator_id: str | None
    starts_at: datetime
    ends_at: datetime

class OperatorWorkProfileRequest(BaseModel):
    operator_id: str
    parking_id: str
    daily_hours: float = 8
    lunch_minutes: int = 60
    days_off: list[int] = []
    work_modality: str = "8h"
    bank_hours: float = 0

class CashSessionOpenRequest(BaseModel):
    parking_id: str
    parking_opening_cash: float = Field(default=0, ge=0)
    convenience_opening_cash: float = Field(default=0, ge=0)

class CashSessionCloseRequest(BaseModel):
    parking_closing_cash: float = Field(default=0, ge=0)
    convenience_closing_cash: float = Field(default=0, ge=0)
    closing_notes: str | None = None


class CashBleedRequest(BaseModel):
    parking_id: str
    amount: float = Field(gt=0)
    reason: str = Field(min_length=3, max_length=255)
    target_type: str = "convenience"  # convenience | parking
    notes: str | None = None


class CostCenterRequest(BaseModel):
    name: str = Field(min_length=2, max_length=120)
    code: str | None = Field(default=None, max_length=30)
    type: str = "both"  # expense, revenue, both
    parking_id: str | None = None


class FinancialEntryRequest(BaseModel):
    parking_id: str | None = None
    service_type: str | None = Field(default=None, max_length=40)
    service_unit_id: str | None = Field(default=None, max_length=36)
    cost_center_id: str | None = None
    # Every manual entry must have an origin/destination account. This keeps
    # the cash book auditable and prevents a launch that cannot be reconciled.
    account_id: str = Field(min_length=1, max_length=36)
    entry_type: str = Field(pattern="^(income|expense)$")
    category: str = Field(min_length=2, max_length=80)
    description: str = Field(min_length=2, max_length=255)
    amount: float = Field(gt=0)
    payment_method: str = "cash"
    account_name: str | None = Field(default=None, max_length=120)
    employee_id: str | None = Field(default=None, max_length=36)
    entry_date: datetime | None = None
    notes: str | None = None


class FinancialAccountRequest(BaseModel):
    name: str = Field(min_length=2, max_length=120)
    account_type: str = Field(default="bank", pattern="^(cash|bank|pix|card|other)$")
    opening_balance: float = 0
    service_type: str | None = Field(default=None, max_length=40)
    service_unit_id: str | None = Field(default=None, max_length=36)


class PayrollRecordRequest(BaseModel):
    employee_id: str | None = Field(default=None, max_length=36)
    employee_name: str = Field(min_length=2, max_length=160)
    competence: str = Field(pattern=r"^\d{4}-(0[1-9]|1[0-2])$")
    gross_amount: float = Field(gt=0)
    discounts_amount: float = Field(default=0, ge=0)
    due_date: datetime
    account_id: str = Field(min_length=1, max_length=36)
    cost_center_id: str | None = Field(default=None, max_length=36)
    service_type: str | None = Field(default=None, max_length=40)
    service_unit_id: str | None = Field(default=None, max_length=36)
    notes: str | None = Field(default=None, max_length=1500)


class PayrollPaymentRequest(BaseModel):
    payment_method: str = Field(default="bank_transfer", pattern=r"^(cash|pix|bank_transfer|credit_card|debit_card)$")
    paid_at: datetime | None = None


class FeatureActivationRequest(BaseModel):
    modality: str = "trial"  # trial, direct_debit, card, pix
    billing_period: str = "monthly"

class ShiftSuggestionRequest(BaseModel):
    parking_id: str | None = None
    tourism_unit_id: str | None = None
    service_type: str = 'parking'
    operator_ids: list[str]
    starts_on: datetime
    ends_on: datetime
    daily_hours: float = 8
    opening_time: str | None = None
    closing_time: str | None = None
    work_regime: str | None = None


class PartnerOperatorResponse(BaseModel):
    id: str
    name: str
    email: str
    phone: str | None
    cpf: str | None = None
    role: str
    permissions: list[str]
    is_active: bool
    created_at: str
    requires_shift: bool = True
    commission_type: str = "percentage"
    commission_value: float | None = None
    salary_amount: float | None = None


class OperatorShiftRequirementRequest(BaseModel):
    requires_shift: bool


class OperatorCompensationRequest(BaseModel):
    commission_type: str = Field(default="percentage", pattern="^(percentage|fixed)$")
    commission_value: float = Field(default=0, ge=0)
    salary_amount: float | None = Field(default=None, ge=0)


class GuideCommissionRequest(BaseModel):
    commission_type: str = 'percentage'
    commission_value: float = 0
    terms: dict[str, dict[str, str | float]] | None = None
    accepts_affiliates: bool | None = None


class ServiceUnitSettingsRequest(BaseModel):
    """Common configuration shared by every partner module/unit."""
    name: str = Field(min_length=2, max_length=160)
    address: str | None = Field(default=None, max_length=240)
    city: str | None = Field(default=None, max_length=120)
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)
    operating_hours: dict[str, dict[str, object] | None] = Field(default_factory=dict)
    accepts_affiliates: bool = False
    is_map_visible: bool = True
    checkin_method: str = Field(default="manual", pattern=r"^(qr|geolocation|manual)$")


class GuideReviewRequest(BaseModel):
    rating: int
    comment: str | None = None


class GuideServiceRequest(BaseModel):
    name: str
    description: str | None = None
    price: float = 0
    duration_minutes: str | None = None
    is_active: bool = True
    schedule: dict[str, str] | None = None


class PartnerFeatureActivationRequest(BaseModel):
    feature_key: str
    quantity: int = 1
    billing_period: str = 'monthly'
    payment_method: str
    contract_months: int | None = None
    notes: str | None = None


class PartnerPayoutAccountRequest(BaseModel):
    pix_key: str = Field(min_length=3, max_length=120)
    account_holder_name: str = Field(min_length=2, max_length=160)
    account_holder_document: str = Field(min_length=11, max_length=18)

    @field_validator("pix_key")
    @classmethod
    def clean_pix_key(cls, value: str) -> str:
        return value.strip()

    @field_validator("account_holder_document")
    @classmethod
    def clean_document(cls, value: str) -> str:
        digits = re.sub(r"\D", "", value)
        if len(digits) not in {11, 14}:
            raise ValueError("Informe um CPF ou CNPJ válido")
        return digits


@router.post("/signup")
async def partner_signup(
    data: PartnerSignupRequest,
    db: AsyncSession = Depends(get_db),
):
    # Validate all uploaded data before an account/tenant is created. This
    # prevents half-created partner accounts when a document is invalid.
    expected_documents = {'alvara'} if data.document_type == 'cnpj' else set()
    uploaded_types: set[str] = set()
    prepared_documents: list[tuple[str, str, bytes]] = []
    for item in data.documents:
        if item.document_type not in PARTNER_DOCUMENT_TYPES:
            raise HTTPException(status_code=422, detail='Tipo de documento inválido')
        if item.document_type == 'insurance_policy' and not data.has_insurance:
            raise HTTPException(status_code=422, detail='Documento de seguro sem seguro informado')
        try:
            content = base64.b64decode(item.content_base64, validate=True)
        except (ValueError, binascii.Error) as exc:
            raise HTTPException(status_code=422, detail='Arquivo de documento inválido') from exc
        if not content or len(content) > 30 * 1024 * 1024:
            raise HTTPException(status_code=413, detail='Cada documento deve ter até 30 MB')
        safe_name = Path(item.file_name).name
        if Path(safe_name).suffix.lower() not in PARTNER_DOCUMENT_EXTENSIONS:
            raise HTTPException(
                status_code=422,
                detail='Envie documentos em PDF, JPG ou PNG.',
            )
        is_supported_content = (
            content.startswith(b'%PDF-')
            or content.startswith(b'\xff\xd8\xff')
            or content.startswith(b'\x89PNG\r\n\x1a\n')
        )
        if not is_supported_content:
            raise HTTPException(
                status_code=422,
                detail='O conteúdo do documento deve ser PDF, JPG ou PNG válido.',
            )
        prepared_documents.append((item.document_type, safe_name, content))
        uploaded_types.add(item.document_type)
    personal_document_present = bool({'rg', 'cnh'} & uploaded_types)
    personal_document_sides_present = (
        {'rg_front', 'rg_back'}.issubset(uploaded_types)
        or {'cnh_front', 'cnh_back'}.issubset(uploaded_types)
    )
    if (
        not expected_documents.issubset(uploaded_types)
        or not (personal_document_present or personal_document_sides_present)
    ):
        raise HTTPException(
            status_code=422,
            detail='Envie o alvará e RG/CNH (arquivo único ou frente e verso) para CNPJ, ou RG/CNH para CPF.',
        )
    if data.has_insurance and 'insurance_policy' not in uploaded_types:
        raise HTTPException(status_code=422, detail='Anexe o documento do seguro informado.')

    created_dir: Path | None = None
    try:
        user = await AuthService.register_partner(db, data)
        profile = PartnerProfile(
            tenant_id=user.tenant_id,
            service_type=data.service_type,
            company_name=data.company_name,
            cnpj=data.document_number,
            document_type=data.document_type,
            document_number=data.document_number,
            registration_status="pending",
            responsible_name=data.responsible_name,
            has_insurance=data.has_insurance,
            insurance_provider=data.insurance_provider,
            instagram=data.instagram or data.website,
            affiliate_code=(
                f"{data.company_name[:3].upper()}-{user.id[:6].upper()}"
                if data.service_type in {"affiliate", "tour_guide"}
                else None
            ),
            approval_status='documents_submitted',
        )
        db.add(profile)
        # Every new partner starts with a small editable chart of accounts and
        # cost centers. This makes the first financial launch usable without
        # coupling the UI to a manual setup step; managers can rename or
        # deactivate these records later.
        db.add_all([
            FinancialAccount(
                tenant_id=user.tenant_id,
                name='Caixa principal',
                account_type='cash',
                opening_balance=0,
            ),
            FinancialAccount(
                tenant_id=user.tenant_id,
                name='Conta PIX',
                account_type='pix',
                opening_balance=0,
            ),
            FinancialCostCenter(
                tenant_id=user.tenant_id,
                name='Operacional',
                code='OPR',
                type='both',
            ),
            FinancialCostCenter(
                tenant_id=user.tenant_id,
                name='Pessoal',
                code='PES',
                type='expense',
            ),
        ])
        created_dir = Path('/app/storage/partner_documents') / user.tenant_id
        created_dir.mkdir(parents=True, exist_ok=True)
        for document_type, safe_name, content in prepared_documents:
            target = created_dir / safe_name
            target.write_bytes(content)
            db.add(PartnerDocument(
                tenant_id=user.tenant_id,
                document_type=document_type,
                file_name=safe_name,
                storage_path=str(target),
                created_at=datetime.utcnow(),
                updated_at=datetime.utcnow(),
            ))
        await db.commit()
    except Exception:
        await db.rollback()
        if created_dir is not None:
            shutil.rmtree(created_dir, ignore_errors=True)
        raise

    await EmailService.send_template(
        db, user.email, 'welcome', 'pt_BR', {'name': user.name}
    )

    return {
        "message": "Partner registered. Documents and inspection are required before publishing.",
        "tenant_id": user.tenant_id,
        "approval_status": profile.approval_status,
    }


@router.get("/me")
async def get_my_partner_profile(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_partner_user(current_user)

    profile_result = await db.execute(
        select(PartnerProfile)
        .where(PartnerProfile.tenant_id == current_user.tenant_id)
        .order_by(PartnerProfile.created_at.asc())
    )
    profiles = profile_result.scalars().all()
    profile = profiles[0] if profiles else None
    has_rental_service = bool(await db.scalar(select(func.count(RentalCompany.id)).where(
        RentalCompany.tenant_id == current_user.tenant_id,
        RentalCompany.is_active.is_(True),
    )) or 0)
    # A tenant may own more than one module.  Do not infer a parking unit just
    # because the legacy Parking aggregate exists; only profiles explicitly
    # advertising parking (or sports fields, which reuse that aggregate for
    # geolocation) may expose those rows in the partner switcher.
    service_types = {
        item.service_type for item in profiles if item.service_type
    }
    if has_rental_service:
        service_types.add('vehicle_rental')
    has_tourism_service = bool(await db.scalar(select(func.count(TourismUnit.id)).where(
        TourismUnit.tenant_id == current_user.tenant_id,
        TourismUnit.is_active.is_(True),
    )) or 0)
    if has_tourism_service:
        service_types.add('tourism_company')

    payment_result = await db.execute(
        select(PartnerPaymentAccount)
        .where(PartnerPaymentAccount.tenant_id == current_user.tenant_id)
        .where(PartnerPaymentAccount.is_default.is_(True))
        .where(PartnerPaymentAccount.is_active.is_(True))
    )
    payment_account = payment_result.scalar_one_or_none()
    tenant = await db.get(Tenant, current_user.tenant_id)
    approved_extra = await db.scalar(select(func.coalesce(func.sum(OperatorPackageRequest.quantity), 0)).where(
        OperatorPackageRequest.tenant_id == current_user.tenant_id,
        OperatorPackageRequest.status == 'approved',
    )) or 0
    parking_count = await db.scalar(select(func.count(Parking.id)).where(
        Parking.tenant_id == current_user.tenant_id, Parking.is_active.is_(True)
    )) or 0
    total_parking_count = await db.scalar(select(func.count(Parking.id)).where(
        Parking.tenant_id == current_user.tenant_id
    )) or 0
    active_service_count = await db.scalar(select(func.count(ParkingService.id)).join(
        Parking, Parking.id == ParkingService.parking_id
    ).where(
        Parking.tenant_id == current_user.tenant_id,
        Parking.is_active.is_(True),
        ParkingService.is_active.is_(True),
    )) or 0
    rental_service_count = await db.scalar(select(func.count(RentalCompany.id)).where(
        RentalCompany.tenant_id == current_user.tenant_id,
        RentalCompany.is_active.is_(True),
    )) or 0
    units_with_services = await db.scalar(select(func.count(func.distinct(Parking.id))).join(
        ParkingService, ParkingService.parking_id == Parking.id
    ).where(
        Parking.tenant_id == current_user.tenant_id,
        Parking.is_active.is_(True),
        ParkingService.is_active.is_(True),
    )) or 0
    # Cada unidade/serviço operacional libera dois operadores. Serviços extras
    # do estacionamento não criam novas cotas; locação é uma unidade própria.
    guide_service_slots = 1 if profile and profile.service_type == 'tour_guide' else 0
    parking_service_slots = int(parking_count)
    operator_slots = parking_service_slots + int(rental_service_count) + guide_service_slots
    base_operator_limit = (
        tenant.operator_limit_override if tenant and tenant.operator_limit_override is not None
        else max(FREE_OPERATOR_LIMIT, operator_slots * FREE_OPERATOR_LIMIT)
    )
    entitlements = (await db.scalars(select(PartnerFeatureEntitlement).where(
        PartnerFeatureEntitlement.tenant_id == current_user.tenant_id,
    ))).all()
    entitlements_by_key = {item.feature_key: item for item in entitlements}
    partner_features = {}
    feature_catalog = []
    for service_type in service_types:
        for feature in features_for_service_type(service_type):
            if feature['key'] not in {item['key'] for item in feature_catalog}:
                feature_catalog.append(feature)
    for feature in feature_catalog:
        item = entitlements_by_key.get(feature['key'])
        is_enabled = item.is_enabled if item else feature['default_is_enabled']
        if item and item.expires_at and item.expires_at.replace(tzinfo=None) <= datetime.utcnow():
            is_enabled = False
        partner_features[feature['key']] = {
            'name': feature['name'],
            'name_en': feature['name_en'],
            'description': feature['description'],
            'description_en': feature['description_en'],
            'is_enabled': is_enabled,
            'is_paid': item.is_paid if item else feature['default_is_paid'],
            'price': item.price if item else 0,
            'billing_period': item.billing_period if item else feature['default_billing_period'],
            'billing_prices': _feature_prices(item) if item else {},
            'payment_terms': _payment_terms(item),
            'expires_at': item.expires_at.isoformat() + 'Z' if item and item.expires_at else None,
            'notes': item.notes if item else None,
            'requestable': feature['requestable'],
            'quantity_based': feature.get('quantity_based', False),
        }

    service_count = 0
    if profile and profile.service_type == 'parking':
        service_count = int(await db.scalar(
            select(func.count(ParkingService.id))
            .join(Parking, Parking.id == ParkingService.parking_id)
            .where(Parking.tenant_id == current_user.tenant_id)
        ) or 0)
    elif profile and profile.service_type == 'tour_guide':
        service_count = int(await db.scalar(
            select(func.count(GuideService.id))
            .join(User, User.id == GuideService.guide_user_id)
            .where(User.tenant_id == current_user.tenant_id)
        ) or 0)
    elif profile and profile.service_type == 'sports_field':
        service_count = int(await db.scalar(
            select(func.count(SportsField.id))
            .join(Parking, Parking.id == SportsField.parking_id)
            .where(
                Parking.tenant_id == current_user.tenant_id,
                SportsField.is_active.is_(True),
            )
        ) or 0)
    elif profile and profile.service_type == 'tourism_company':
        service_count = int(await db.scalar(
            select(func.count(TourismOffer.id))
            .join(TourismUnit, TourismUnit.id == TourismOffer.unit_id)
            .where(
                TourismUnit.tenant_id == current_user.tenant_id,
                TourismUnit.is_active.is_(True),
                TourismOffer.is_active.is_(True),
            )
        ) or 0)
    # Base count is needed for entitlement limits before the detailed unit
    # queries below apply operator scoping. It is replaced with the scoped
    # count immediately before building the response.
    unit_count = int(total_parking_count) + int(rental_service_count) + (1 if has_tourism_service else 0)
    approved_requests = (await db.scalars(select(PartnerFeatureRequest).where(
        PartnerFeatureRequest.tenant_id == current_user.tenant_id,
        PartnerFeatureRequest.status.in_(['approved', 'payment_received']),
        PartnerFeatureRequest.feature_key.in_(['additional_units', 'additional_services']),
    ))).all()
    approved_capacities = {
        key: max(
            [
                int(item.capacity_after or 0)
                for item in approved_requests
                if item.feature_key == key
            ]
            or [1]
        )
        for key in ('additional_units', 'additional_services')
    }
    unit_addon = partner_features.get('additional_units', {})
    service_addon = partner_features.get('additional_services', {})
    unit_limit = max(unit_count, approved_capacities['additional_units'])
    service_limit = max(service_count, approved_capacities['additional_services'])
    if unit_addon.get('is_paid') is False:
        unit_limit = 1000000
    elif unit_addon.get('is_enabled') is False:
        unit_limit = unit_count
    if service_addon.get('is_paid') is False:
        service_limit = 1000000
    elif service_addon.get('is_enabled') is False:
        service_limit = service_count

    operator_count = int(await db.scalar(select(func.count(User.id)).where(
        User.tenant_id == current_user.tenant_id,
        User.role == UserRoleEnum.OPERATOR,
        User.deleted_at.is_(None),
    )) or 0)

    parking_rows = (await db.scalars(select(Parking).where(
        Parking.tenant_id == current_user.tenant_id,
        Parking.is_active.is_(True),
    ).order_by(Parking.created_at))).all()
    if current_user.role == UserRoleEnum.OPERATOR:
        if current_user.requires_shift:
            now = _now_schedule_local()
            active_parking_ids = set((await db.scalars(select(OperatorWorkShift.parking_id).where(
                OperatorWorkShift.operator_id == current_user.id,
                OperatorWorkShift.starts_at <= now,
                OperatorWorkShift.ends_at >= now,
            ))).all())
        else:
            active_parking_ids = set((await db.scalars(select(OperatorParkingAssignment.parking_id).where(
                OperatorParkingAssignment.operator_id == current_user.id,
                OperatorParkingAssignment.deleted_at.is_(None),
            ))).all())
        parking_rows = [row for row in parking_rows if row.id in active_parking_ids]
    rental_rows = (await db.scalars(select(RentalCompany).where(
        RentalCompany.tenant_id == current_user.tenant_id,
        RentalCompany.is_active.is_(True),
    ).order_by(RentalCompany.created_at))).all()
    if current_user.role == UserRoleEnum.OPERATOR:
        if current_user.requires_shift:
            now = _now_schedule_local()
            active_rental_ids = set((await db.scalars(select(OperatorWorkShift.rental_company_id).where(
                OperatorWorkShift.operator_id == current_user.id,
                OperatorWorkShift.service_type == 'vehicle_rental',
                OperatorWorkShift.starts_at <= now,
                OperatorWorkShift.ends_at >= now,
            ))).all())
        else:
            active_rental_ids = set((await db.scalars(select(OperatorServiceAssignment.service_unit_id).where(
                OperatorServiceAssignment.operator_id == current_user.id,
                OperatorServiceAssignment.service_type == 'vehicle_rental',
                OperatorServiceAssignment.deleted_at.is_(None),
            ))).all())
        rental_rows = [row for row in rental_rows if row.id in active_rental_ids]
    tourism_rows = (await db.scalars(select(TourismUnit).where(
        TourismUnit.tenant_id == current_user.tenant_id,
        TourismUnit.is_active.is_(True),
    ).order_by(TourismUnit.created_at))).all()
    if current_user.role == UserRoleEnum.OPERATOR:
        if current_user.requires_shift:
            now = _now_schedule_local()
            active_tourism_ids = set((await db.scalars(select(OperatorWorkShift.tourism_unit_id).where(
                OperatorWorkShift.operator_id == current_user.id,
                OperatorWorkShift.service_type.in_(['tourism_company', 'tourism']),
                OperatorWorkShift.starts_at <= now,
                OperatorWorkShift.ends_at >= now,
            ))).all())
        else:
            active_tourism_ids = set((await db.scalars(select(OperatorServiceAssignment.service_unit_id).where(
                OperatorServiceAssignment.operator_id == current_user.id,
                OperatorServiceAssignment.service_type.in_(['tourism_company', 'tourism']),
                OperatorServiceAssignment.deleted_at.is_(None),
            ))).all())
        tourism_rows = [row for row in tourism_rows if row.id in active_tourism_ids]

    # Never expose the legacy parking aggregate to a partner that does not
    # advertise parking (or sports fields) as one of its modules.  This keeps
    # tourism/rental service switchers isolated even when old data exists in
    # the same tenant.
    if not (service_types & {"parking", "sports_field"}):
        parking_rows = []
    unit_count = len(parking_rows) + len(rental_rows) + len(tourism_rows)
    matrix_parking_id = parking_rows[0].id if parking_rows else None
    primary_unit_service_type = profile.service_type if profile else 'parking'
    service_units = [
        {
            'id': row.id,
            'service_type': (
                'sports_field'
                if primary_unit_service_type == 'sports_field'
                else 'parking'
            ),
            'name': row.name,
            'unit_kind': 'matrix' if row.id == matrix_parking_id else 'branch',
            'parent_unit_id': None,
            'is_active': bool(row.is_active),
        }
        for row in parking_rows
    ] + [
        {
            'id': row.id,
            'service_type': 'vehicle_rental',
            'name': row.name,
            'unit_kind': row.unit_kind,
            'parent_unit_id': row.parent_unit_id,
            'is_active': bool(row.is_active),
        }
        for row in rental_rows
    ] + [
        {
            'id': row.id,
            'service_type': 'tourism_company',
            'name': row.name,
            'unit_kind': row.unit_kind,
            'parent_unit_id': row.parent_unit_id,
            'is_active': bool(row.is_active),
        }
        for row in tourism_rows
    ]

    return {
        "tenant_id": current_user.tenant_id,
        "role": current_user.role.value,
        "requires_shift": current_user.requires_shift,
        "permissions": _user_permissions(current_user),
        "available_operator_permissions": OPERATOR_PERMISSION_LABELS,
        "user_email": current_user.email,
        "service_type": profile.service_type if profile else None,
        "service_types": sorted(service_types),
        "service_units": service_units,
        "has_rental_service": has_rental_service,
        "document_type": profile.document_type if profile else None,
        "document_number": profile.document_number if profile else None,
        "company_name": profile.company_name if profile else None,
        "approval_status": profile.approval_status
        if profile
        else "missing_profile",
        "operator_limit": int(base_operator_limit) + int(approved_extra),
        "operator_count": operator_count,
        "unit_count": unit_count,
        "unit_limit": unit_limit,
        "service_count": service_count,
        "service_limit": service_limit,
        "features": partner_features,
        "payment_account": {
            "provider": payment_account.provider,
            "status": payment_account.status,
            "account_label": payment_account.account_label,
        }
        if payment_account
        else None,
    }


def _payout_account_payload(account: PartnerPaymentAccount | None) -> dict | None:
    if account is None:
        return None
    key = account.pix_key or ""
    masked = f"{key[:3]}***{key[-4:]}" if len(key) > 7 else ("***" if key else None)
    return {
        "id": account.id,
        "type": "pix",
        "label": account.account_label,
        "pixKey": masked,
        "holderName": account.account_holder_name,
        "verificationStatus": account.verification_status,
        "isActive": bool(account.is_active),
    }


@router.get("/payout-account")
async def get_payout_account(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_partner_user(current_user)
    account = await db.scalar(
        select(PartnerPaymentAccount)
        .where(PartnerPaymentAccount.tenant_id == current_user.tenant_id)
        .where(PartnerPaymentAccount.is_default.is_(True))
        .where(PartnerPaymentAccount.is_active.is_(True))
    )
    return _payout_account_payload(account) or {}


@router.put("/payout-account")
async def save_payout_account(
    data: PartnerPayoutAccountRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_partner_user(current_user)
    profile = await db.scalar(
        select(PartnerProfile).where(PartnerProfile.tenant_id == current_user.tenant_id)
    )
    expected_document = re.sub(r"\D", "", (profile.document_number if profile else "") or "")
    if not expected_document:
        raise HTTPException(
            status_code=409,
            detail="Finalize a validação do CPF/CNPJ do parceiro antes de cadastrar a conta de repasse.",
        )
    if expected_document and data.account_holder_document != expected_document:
        raise HTTPException(
            status_code=422,
            detail="A chave Pix deve estar vinculada ao CPF/CNPJ validado do parceiro.",
        )
    account = await db.scalar(
        select(PartnerPaymentAccount)
        .where(PartnerPaymentAccount.tenant_id == current_user.tenant_id)
        .where(PartnerPaymentAccount.is_default.is_(True))
    )
    if account is None:
        account = PartnerPaymentAccount(
            tenant_id=current_user.tenant_id,
            provider="mercado_pago",
            provider_account_id="pending_oauth_link",
            account_label="Conta Pix do parceiro",
            is_default=True,
            is_active=True,
        )
        db.add(account)
    account.pix_key = data.pix_key
    account.account_holder_name = " ".join(data.account_holder_name.split())
    account.account_holder_document = data.account_holder_document
    account.verification_status = "pending_provider_verification"
    account.status = "pending_verification"
    await db.commit()
    await db.refresh(account)
    return _payout_account_payload(account)


@router.get('/feature-requests')
async def list_my_partner_feature_requests(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_partner_user(current_user)
    rows = (await db.scalars(
        select(PartnerFeatureRequest)
        .where(PartnerFeatureRequest.tenant_id == current_user.tenant_id)
        .order_by(PartnerFeatureRequest.created_at.desc())
    )).all()
    return [
        {
            'id': row.id,
            'feature_key': row.feature_key,
            'quantity': row.quantity,
            'total_price': row.total_price,
            'billing_period': row.billing_period,
            'payment_terms': _payment_terms(row),
            'payment_method': row.payment_method,
            'has_receipt': bool(row.receipt_path),
            'status': row.status,
            'created_at': row.created_at.isoformat() + 'Z',
        }
        for row in rows
    ]


@router.post('/feature-requests', status_code=201)
async def request_partner_feature(
    data: PartnerFeatureActivationRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_partner_user(current_user)
    if current_user.role == UserRoleEnum.OPERATOR:
        raise HTTPException(status_code=403, detail='Somente gestor pode solicitar funcionalidades')
    if data.quantity < 1 or data.quantity > 100:
        raise HTTPException(status_code=422, detail='Quantidade inválida')
    profile = await db.scalar(select(PartnerProfile).where(
        PartnerProfile.tenant_id == current_user.tenant_id
    ))
    feature = feature_by_key(profile.service_type if profile else None, data.feature_key)
    if feature is None or not feature['requestable']:
        raise HTTPException(status_code=404, detail='Funcionalidade não disponível para este parceiro')
    if not feature.get('quantity_based') and data.quantity != 1:
        raise HTTPException(status_code=422, detail='Esta solicitação não aceita quantidade')

    entitlement = await db.scalar(select(PartnerFeatureEntitlement).where(
        PartnerFeatureEntitlement.tenant_id == current_user.tenant_id,
        PartnerFeatureEntitlement.feature_key == data.feature_key,
    ))
    is_enabled = entitlement.is_enabled if entitlement else feature['default_is_enabled']
    is_paid = entitlement.is_paid if entitlement else feature['default_is_paid']
    unit_price = float(entitlement.price if entitlement else 0)
    billing_period = entitlement.billing_period if entitlement else feature['default_billing_period']
    if not is_paid:
        raise HTTPException(status_code=409, detail='Esta funcionalidade está configurada como gratuita; solicite ajuda ao suporte')
    if data.feature_key in {'additional_units', 'additional_services'} and not is_enabled:
        raise HTTPException(status_code=403, detail={
            'code': 'feature_locked', 'feature_key': data.feature_key,
            'message': 'A gestão do sistema desativou novas solicitações para este recurso.',
        })
    if data.feature_key not in {'additional_units', 'additional_services'} and is_enabled:
        raise HTTPException(status_code=409, detail='Esta funcionalidade já está liberada')

    if data.billing_period not in {'monthly', 'annual'}:
        raise HTTPException(status_code=422, detail='Escolha uma modalidade de cobrança válida')
    if data.payment_method not in {'credit_card', 'debit_card', 'pix'}:
        raise HTTPException(status_code=422, detail='Escolha Pix, débito ou crédito')
    prices = _feature_prices(entitlement) if entitlement else {}
    unit_price = float(prices.get(data.billing_period, unit_price if billing_period == data.billing_period else 0))
    if unit_price <= 0:
        raise HTTPException(status_code=409, detail='O valor desta modalidade ainda não foi configurado pela gestão do app')
    terms = _payment_terms(entitlement)
    selected_terms = terms[data.billing_period]
    contract_months = int(data.contract_months or selected_terms['minimum_months'])
    if data.billing_period == 'monthly':
        contract_months = max(contract_months, 6)
    else:
        contract_months = max(contract_months, 12)
    discount = float((selected_terms.get('discounts') or {}).get(data.payment_method, 0))
    gross_total = unit_price * data.quantity
    if data.billing_period == 'monthly':
        gross_total *= contract_months
    discounted_total = round(gross_total * (1 - discount / 100), 2)
    installment_amount = round(discounted_total / selected_terms['installments'], 2)

    pending = await db.scalar(select(PartnerFeatureRequest).where(
        PartnerFeatureRequest.tenant_id == current_user.tenant_id,
        PartnerFeatureRequest.feature_key == data.feature_key,
        PartnerFeatureRequest.status.in_(['pending_payment', 'pending_review']),
    ))
    if pending:
        raise HTTPException(status_code=409, detail='Já existe uma solicitação pendente para esta funcionalidade')

    request = PartnerFeatureRequest(
        tenant_id=current_user.tenant_id,
        feature_key=data.feature_key,
        requested_by=current_user.id,
        quantity=data.quantity,
        unit_price=unit_price,
        total_price=discounted_total,
        billing_period=data.billing_period,
        payment_terms=json.dumps({
            **selected_terms,
            'contract_months': contract_months,
            'discount_percentage': discount,
            'gross_total': round(gross_total, 2),
            'installment_amount': installment_amount,
        }),
        payment_method=data.payment_method,
        status='pending_payment',
        notes=(data.notes or '').strip() or None,
    )
    db.add(request)
    await db.commit()
    await db.refresh(request)
    return {
        'id': request.id,
        'tenant_id': request.tenant_id,
        'feature_key': request.feature_key,
        'quantity': request.quantity,
        'unit_price': request.unit_price,
        'total_price': request.total_price,
        'billing_period': request.billing_period,
        'payment_method': request.payment_method,
        'contract_months': contract_months,
        'discount_percentage': discount,
        'gross_total': round(gross_total, 2),
        'installment_amount': installment_amount,
        'status': request.status,
        'created_at': request.created_at.isoformat() + 'Z',
    }


@router.post('/feature-requests/{request_id}/receipt')
async def upload_partner_feature_receipt(
    request_id: str,
    file: UploadFile = File(...),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_partner_user(current_user)
    if current_user.role == UserRoleEnum.OPERATOR:
        raise HTTPException(status_code=403, detail='Somente o gestor pode enviar comprovante')
    item = await db.scalar(select(PartnerFeatureRequest).where(
        PartnerFeatureRequest.id == request_id,
        PartnerFeatureRequest.tenant_id == current_user.tenant_id,
    ))
    if item is None:
        raise HTTPException(status_code=404, detail='Solicitação não encontrada')
    if item.status != 'payment_received':
        raise HTTPException(status_code=409, detail='Esta solicitação não aguarda comprovante')
    if file.content_type not in {'application/pdf', 'image/jpeg', 'image/png'}:
        raise HTTPException(status_code=422, detail='Anexe comprovante em PDF, JPG ou PNG')
    content = await file.read()
    if not content or len(content) > 30 * 1024 * 1024:
        raise HTTPException(status_code=413, detail='O comprovante deve ter até 30 MB')
    target_dir = Path('/app/storage/feature_requests') / current_user.tenant_id
    target_dir.mkdir(parents=True, exist_ok=True)
    suffix = Path(file.filename or 'receipt').suffix.lower()
    target = target_dir / f'{item.id}{suffix}'
    target.write_bytes(content)
    item.receipt_path = str(target)
    item.status = 'pending_review'
    await db.commit()
    return {'id': item.id, 'status': item.status, 'has_receipt': True}


@router.post('/feature-requests/{request_id}/pay')
async def pay_partner_feature_request(
    request_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Register local payment simulation before proof submission."""
    _ensure_partner_user(current_user)
    if current_user.role == UserRoleEnum.OPERATOR:
        raise HTTPException(status_code=403, detail='Somente o gestor pode pagar esta funcionalidade')
    item = await db.scalar(select(PartnerFeatureRequest).where(
        PartnerFeatureRequest.id == request_id,
        PartnerFeatureRequest.tenant_id == current_user.tenant_id,
    ))
    if item is None:
        raise HTTPException(status_code=404, detail='Solicitação não encontrada')
    if item.status == 'payment_received':
        return {'id': item.id, 'status': item.status, 'is_simulated': True}
    if item.status != 'pending_payment':
        raise HTTPException(status_code=409, detail='Esta solicitação não aguarda pagamento')
    item.status = 'payment_received'
    if item.feature_key == 'additional_units':
        current_capacity = int(await db.scalar(select(func.count(Parking.id)).where(
            Parking.tenant_id == item.tenant_id,
        )) or 0)
    else:
        current_capacity = int(await db.scalar(
            select(func.count(ParkingService.id))
            .join(Parking, Parking.id == ParkingService.parking_id)
            .where(Parking.tenant_id == item.tenant_id)
        ) or 0)
    item.capacity_after = max(current_capacity, 1) + int(item.quantity)
    if item.feature_key not in {'additional_units', 'additional_services'}:
        entitlement = await db.scalar(select(PartnerFeatureEntitlement).where(
            PartnerFeatureEntitlement.tenant_id == item.tenant_id,
            PartnerFeatureEntitlement.feature_key == item.feature_key,
        ))
        if entitlement is not None:
            entitlement.is_enabled = True
    item.notes = ((item.notes + ' | ') if item.notes else '') + 'Pagamento simulado registrado; comprovante pendente.'
    await db.commit()
    return {'id': item.id, 'status': item.status, 'is_simulated': True, 'amount': item.total_price, 'method': item.payment_method}


def _feature_prices(item: PartnerFeatureEntitlement | None) -> dict[str, float]:
    if item is None:
        return {}
    try:
        values = json.loads(item.billing_prices or '{}')
    except json.JSONDecodeError:
        values = {}
    if 'monthly' not in values and 'one_time' in values:
        values['monthly'] = values['one_time']
    if not values and item.price > 0:
        values[item.billing_period] = item.price
    return {key: float(value) for key, value in values.items() if key in {'monthly', 'annual'}}


@router.post('/me/documents', status_code=201)
async def upload_partner_document(
    document_type: str,
    file: UploadFile = File(...),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_partner_user(current_user)
    document_type = document_type.strip().lower()
    if document_type not in PARTNER_DOCUMENT_TYPES:
        raise HTTPException(status_code=422, detail='Invalid partner document type')
    if file.content_type not in {'application/pdf', 'image/jpeg', 'image/png'}:
        raise HTTPException(status_code=422, detail='Document must be PDF, JPG or PNG')

    profile = await db.scalar(
        select(PartnerProfile).where(PartnerProfile.tenant_id == current_user.tenant_id)
    )
    if not profile:
        raise HTTPException(status_code=404, detail='Partner profile not found')
    expected = {'cnpj': {'alvara'}, 'cpf': set()}.get(profile.document_type)
    if expected and document_type not in expected and document_type not in {'rg', 'cnh'}:
        raise HTTPException(status_code=422, detail='Document type does not match the partner document')

    safe_name = Path(file.filename or 'document').name
    target_dir = Path('/app/storage/partner_documents') / current_user.tenant_id
    target_dir.mkdir(parents=True, exist_ok=True)
    target = target_dir / safe_name
    target.write_bytes(await file.read())
    document = PartnerDocument(
        tenant_id=current_user.tenant_id,
        document_type=document_type,
        file_name=safe_name,
        storage_path=str(target),
        created_at=datetime.utcnow(),
        updated_at=datetime.utcnow(),
    )
    db.add(document)
    profile.approval_status = 'documents_submitted'
    await db.commit()
    return {
        'id': document.id,
        'document_type': document_type,
        'file_name': safe_name,
        'approval_status': profile.approval_status,
    }


@router.get('/affiliate/links')
async def list_affiliate_links(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Services explicitly approved for the signed-in affiliate.

    This endpoint intentionally has no guide, shift, parking-map or operation
    data. It is the compact contract consumed by the affiliate marketplace and
    public referral page.
    """
    profile = await _require_affiliate_account(db, current_user)
    links = (await db.scalars(
        select(AffiliateServiceLink)
        .where(
            AffiliateServiceLink.affiliate_user_id == current_user.id,
            AffiliateServiceLink.deleted_at.is_(None),
        )
        .order_by(AffiliateServiceLink.created_at.desc())
    )).all()
    payload = []
    for link in links:
        name = "Serviço parceiro"
        description = "Serviço disponível para indicação"
        city = ""
        image_url = None
        whatsapp = None
        if link.service_type == "tourism_company":
            unit = await db.get(TourismUnit, link.service_unit_id)
            if unit:
                name = unit.name
                description = unit.description or description
                city = unit.city or ""
                image_url = unit.logo_url
                whatsapp = unit.whatsapp_phone
        elif link.service_type == "parking":
            parking = await db.get(Parking, link.service_unit_id)
            if parking:
                name = parking.name
                description = "Estacionamento parceiro ServiceHub"
                city = parking.city
        elif link.service_type == "vehicle_rental":
            company = await db.get(RentalCompany, link.service_unit_id)
            if company:
                name = company.name
                description = "Locação de veículos parceira ServiceHub"
                city = company.city or ""
                image_url = company.logo_file_url
        payload.append({
            "id": link.id,
            "status": link.status,
            "service_type": link.service_type,
            "service_unit_id": link.service_unit_id,
            "offer_id": link.offer_id,
            "partner_tenant_id": link.partner_tenant_id,
            "name": name,
            "description": description,
            "city": city,
            "image_url": image_url,
            "whatsapp_phone": whatsapp,
            "commission_type": link.commission_type,
            "commission_value": float(link.commission_value or 0),
            "affiliate_code": profile.affiliate_code,
            # The public link opens the partner's initial service page.  Both
            # values must be preserved by the client until a reservation is
            # created; `affiliate` is kept for existing tourism URLs and
            # `ref_link` identifies the approved partner relationship.
            "reservation_url": (
                f"/services/{link.service_type}/{link.service_unit_id}"
                f"?affiliate={profile.affiliate_code or ''}&ref_link={link.id}"
            ),
        })
    return payload


@router.get('/affiliate/dashboard')
async def affiliate_dashboard(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    profile = await _require_affiliate_account(db, current_user)
    approved = int(await db.scalar(select(func.count(AffiliateServiceLink.id)).where(
        AffiliateServiceLink.affiliate_user_id == current_user.id,
        AffiliateServiceLink.status == "approved",
        AffiliateServiceLink.deleted_at.is_(None),
    )) or 0)
    # Reservation conversion is currently persisted only by tourism. The API
    # still returns a stable aggregate shape for the generic affiliate UI.
    code = profile.affiliate_code or ""
    converted = int(await db.scalar(select(func.count(TourismReservation.id)).where(
        TourismReservation.affiliate_code == code,
        TourismReservation.payment_status == "paid",
    )) or 0)
    commission = await db.scalar(select(func.coalesce(func.sum(TourismReservation.affiliate_commission_amount), 0)).where(
        TourismReservation.affiliate_code == code,
        TourismReservation.payment_status == "paid",
    )) or 0
    return {
        "affiliate_code": code,
        "approved_services": approved,
        "confirmed_reservations": converted,
        "commission_to_receive": round(float(commission), 2),
        # Click tracking is introduced with public referral redirects. Keep a
        # safe, explicit zero instead of inventing a metric in the UI.
        "link_clicks": 0,
    }


@router.get('/affiliates')
async def partner_affiliates(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Return the affiliate relationships owned by the signed-in partner.

    This is intentionally service-type agnostic.  A tourism, rental, parking
    or future service unit uses the same partner workspace; guide-only data is
    not mixed into this response.
    """
    if current_user.role not in {
        UserRoleEnum.PARTNER_MANAGER,
        UserRoleEnum.OPERATOR,
        UserRoleEnum.SUPER_ADMIN,
    }:
        raise HTTPException(status_code=403, detail='Partner access required')

    links = (await db.execute(
        select(AffiliateServiceLink, User)
        .join(User, User.id == AffiliateServiceLink.affiliate_user_id)
        .where(
            AffiliateServiceLink.partner_tenant_id == current_user.tenant_id,
            AffiliateServiceLink.deleted_at.is_(None),
        )
        .order_by(AffiliateServiceLink.created_at.desc())
    )).all()
    partner_profile = await db.scalar(select(PartnerProfile).where(
        PartnerProfile.tenant_id == current_user.tenant_id,
    ))
    partner_name = partner_profile.company_name if partner_profile else "Parceiro"
    module_labels = {
        "tourism_company": "Agência de turismo",
        "tourism_guide": "Turismo / guia",
        "vehicle_rental": "Locação de veículos",
        "parking": "Estacionamento",
        "sports_fields": "Campos e quadras",
        "car_wash": "Lava-jato",
    }
    rows = []
    for link, affiliate in links:
        name = 'Serviço parceiro'
        offer_name = None
        if link.service_type == 'tourism_company':
            unit = await db.get(TourismUnit, link.service_unit_id)
            name = unit.name if unit else name
            # A tourism affiliate may be approved for a specific offer.  The
            # table must show the promoted offer (for example, “Volta à Ilha”)
            # instead of repeating the partner/unit name.
            if link.offer_id:
                offer = await db.get(TourismOffer, link.offer_id)
                if offer and offer.unit_id == link.service_unit_id:
                    name = offer.name
                    offer_name = offer.name
        elif link.service_type == 'vehicle_rental':
            company = await db.get(RentalCompany, link.service_unit_id)
            name = company.name if company else name
        elif link.service_type == 'parking':
            parking = await db.get(Parking, link.service_unit_id)
            name = parking.name if parking else name

        code = affiliate.id
        profile = await db.scalar(select(PartnerProfile).where(
            PartnerProfile.tenant_id == affiliate.tenant_id,
        ))
        affiliate_code = profile.affiliate_code if profile else None
        converted = 0
        commission = 0.0
        if affiliate_code:
            converted = int(await db.scalar(select(func.count(TourismReservation.id)).where(
                TourismReservation.affiliate_code == affiliate_code,
                TourismReservation.payment_status == 'paid',
            )) or 0)
            commission = float(await db.scalar(select(func.coalesce(
                func.sum(TourismReservation.affiliate_commission_amount), 0
            )).where(
                TourismReservation.affiliate_code == affiliate_code,
                TourismReservation.payment_status == 'paid',
            )) or 0)
        rows.append({
            'id': link.id,
            'affiliate_name': affiliate.name,
            'affiliate_email': affiliate.email,
            'affiliate_code': affiliate_code,
            'partner_name': partner_name,
            'service_type': link.service_type,
            'module_name': module_labels.get(link.service_type, link.service_type),
            'service_unit_id': link.service_unit_id,
            'offer_id': link.offer_id,
            'offer_name': offer_name,
            'service_name': name,
            'status': link.status,
            'commission_type': link.commission_type,
            'commission_value': float(link.commission_value or 0),
            'converted_reservations': converted,
            'commission_to_pay': round(commission, 2),
            'created_at': link.created_at.isoformat() if link.created_at else None,
        })
    return {
        'items': rows,
        'summary': {
            'total_affiliates': len({row['affiliate_code'] or row['affiliate_email'] for row in rows}),
            'approved': sum(row['status'] == 'approved' for row in rows),
            'pending': sum(row['status'] == 'pending' for row in rows),
            'converted_reservations': sum(row['converted_reservations'] for row in rows),
            'commission_to_pay': round(sum(row['commission_to_pay'] for row in rows), 2),
        },
    }


@router.post('/affiliates/{link_id}/approve')
async def approve_partner_affiliate(
    link_id: str,
    data: AffiliateApprovalInput | None = None,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Approve a generic affiliate relationship for this partner tenant."""
    if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN}:
        raise HTTPException(status_code=403, detail='Only a partner manager can approve affiliates')
    link = await db.scalar(select(AffiliateServiceLink).where(
        AffiliateServiceLink.id == link_id,
        AffiliateServiceLink.partner_tenant_id == current_user.tenant_id,
        AffiliateServiceLink.deleted_at.is_(None),
    ))
    if link is None:
        raise HTTPException(status_code=404, detail='Affiliate request not found')
    link.status = 'approved'
    # Commission is defined on each service/offer.  Keep the legacy columns
    # untouched so old links remain readable, but never let approval override
    # the commercial rule configured by the partner.
    await db.commit()
    return {
        'id': link.id,
        'status': link.status,
        'commission_type': link.commission_type,
        'commission_value': float(link.commission_value),
    }


async def _service_unit_for_settings(
    db: AsyncSession, current_user: User, service_type: str, unit_id: str
):
    """Resolve a module unit without treating all modules as parking."""
    if service_type in {'parking', 'sports_field'}:
        unit = await db.scalar(select(Parking).where(
            Parking.id == unit_id, Parking.tenant_id == current_user.tenant_id
        ))
    elif service_type == 'vehicle_rental':
        unit = await db.scalar(select(RentalCompany).where(
            RentalCompany.id == unit_id, RentalCompany.tenant_id == current_user.tenant_id
        ))
    elif service_type in {'tourism', 'tourism_company'}:
        unit = await db.scalar(select(TourismUnit).where(
            TourismUnit.id == unit_id, TourismUnit.tenant_id == current_user.tenant_id
        ))
    elif service_type == 'car_wash':
        unit = await db.scalar(select(CarWashUnit).where(
            CarWashUnit.id == unit_id, CarWashUnit.tenant_id == current_user.tenant_id
        ))
    else:
        unit = None
    if unit is None:
        raise HTTPException(status_code=404, detail='Unidade do módulo não encontrada')
    return unit


def _service_unit_settings_payload(profile: PartnerProfile, unit, service_type: str) -> dict:
    hours = getattr(unit, 'operating_hours', None)
    try:
        hours = json.loads(hours or '{}') if isinstance(hours, str) else (hours or {})
    except (TypeError, ValueError):
        hours = {}
    return {
        'id': unit.id,
        'service_type': service_type,
        'name': unit.name,
        'address': getattr(unit, 'address', None),
        'city': getattr(unit, 'city', None),
        'latitude': getattr(unit, 'latitude', getattr(unit, 'lat', None)),
        'longitude': getattr(unit, 'longitude', getattr(unit, 'lng', None)),
        'operating_hours': hours,
        'accepts_affiliates': bool(getattr(unit, 'accepts_affiliates', getattr(unit, 'accepts_guide_affiliates', False))),
        'is_map_visible': bool(profile.is_map_visible),
        'checkin_method': getattr(unit, 'checkin_method', 'manual'),
    }


@router.get('/service-units/{service_type}/{unit_id}/settings')
async def get_service_unit_settings(
    service_type: str,
    unit_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_partner_user(current_user)
    profile_type = 'tourism_company' if service_type == 'tourism' else service_type
    profile = await db.scalar(select(PartnerProfile).where(
        PartnerProfile.tenant_id == current_user.tenant_id,
        PartnerProfile.service_type == profile_type,
    ))
    if profile is None:
        raise HTTPException(status_code=404, detail='Perfil do módulo não encontrado')
    unit = await _service_unit_for_settings(db, current_user, service_type, unit_id)
    return _service_unit_settings_payload(profile, unit, service_type)


@router.put('/service-units/{service_type}/{unit_id}/settings')
async def update_service_unit_settings(
    service_type: str,
    unit_id: str,
    data: ServiceUnitSettingsRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_partner_user(current_user)
    if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN}:
        raise HTTPException(status_code=403, detail='Somente o gestor pode editar a configuração da unidade')
    profile_type = 'tourism_company' if service_type == 'tourism' else service_type
    profile = await db.scalar(select(PartnerProfile).where(
        PartnerProfile.tenant_id == current_user.tenant_id,
        PartnerProfile.service_type == profile_type,
    ))
    if profile is None:
        raise HTTPException(status_code=404, detail='Perfil do módulo não encontrado')
    unit = await _service_unit_for_settings(db, current_user, service_type, unit_id)
    unit.name = data.name.strip()
    unit.address = data.address.strip() if data.address else None
    unit.city = data.city.strip() if data.city else None
    if service_type in {'parking', 'sports_field'}:
        unit.lat, unit.lng = data.latitude, data.longitude
        unit.accepts_guide_affiliates = data.accepts_affiliates
    elif service_type != 'car_wash':
        unit.latitude, unit.longitude = data.latitude, data.longitude
        if hasattr(unit, 'accepts_affiliates'):
            unit.accepts_affiliates = data.accepts_affiliates
    else:
        unit.latitude, unit.longitude = data.latitude, data.longitude
    if hasattr(unit, 'checkin_method'):
        unit.checkin_method = data.checkin_method
    unit.operating_hours = json.dumps(data.operating_hours, ensure_ascii=False)
    profile.is_map_visible = data.is_map_visible
    await db.commit()
    return _service_unit_settings_payload(profile, unit, service_type)


@router.get('/guide/parkings')
async def guide_parkings(
    city: str | None = Query(default=None, min_length=2),
    latitude: float | None = Query(default=None),
    longitude: float | None = Query(default=None),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    profile = await db.scalar(select(PartnerProfile).where(PartnerProfile.tenant_id == current_user.tenant_id))
    if current_user.role != UserRoleEnum.TOUR_GUIDE and (not profile or profile.service_type not in {'tour_guide', 'tourism_company'}):
        raise HTTPException(status_code=403, detail='Guide account required')
    await _ensure_partner_feature(db, current_user, 'guide_affiliations')
    links = (await db.scalars(select(GuideParkingLink).where(GuideParkingLink.guide_user_id == current_user.id))).all()
    linked = {link.parking_id: link for link in links}
    parkings = list((await db.scalars(select(Parking).where(Parking.is_active.is_(True)))).all())
    if city:
        city_key = city.strip().casefold()
        parkings = [parking for parking in parkings if city_key in parking.city.casefold()]
    if latitude is not None and longitude is not None:
        parkings.sort(key=lambda parking: (parking.lat - latitude) ** 2 + (parking.lng - longitude) ** 2)
    return [
        {
            'id': parking.id,
            'name': parking.name,
            'city': parking.city,
            'status': linked[parking.id].status if parking.id in linked else 'not_linked',
            'accepts_affiliates': parking.accepts_guide_affiliates,
            'link_id': linked[parking.id].id if parking.id in linked else None,
            'commission_type': linked[parking.id].commission_type if parking.id in linked else None,
            'commission_value': float(linked[parking.id].commission_value) if parking.id in linked and linked[parking.id].commission_value else None,
            'commission_terms': json.loads(linked[parking.id].commission_terms) if parking.id in linked and linked[parking.id].commission_terms else {},
            'offer_terms': json.loads(parking.guide_commission_terms) if parking.guide_commission_terms else {},
        }
        for parking in parkings
    ]


@router.post('/guide/parkings/{parking_id}')
async def request_guide_parking_link(
    parking_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    profile = await db.scalar(select(PartnerProfile).where(PartnerProfile.tenant_id == current_user.tenant_id))
    if current_user.role != UserRoleEnum.TOUR_GUIDE and (not profile or profile.service_type not in {'tour_guide', 'tourism_company'}):
        raise HTTPException(status_code=403, detail='Guide account required')
    await _ensure_partner_feature(db, current_user, 'guide_affiliations')
    parking = await db.scalar(select(Parking).where(Parking.id == parking_id, Parking.is_active.is_(True)))
    if parking is None:
        raise HTTPException(status_code=404, detail='Parking not found')
    if not parking.accepts_guide_affiliates:
        raise HTTPException(status_code=409, detail='This partner is not accepting affiliate requests')
    existing = await db.scalar(select(GuideParkingLink).where(GuideParkingLink.guide_user_id == current_user.id, GuideParkingLink.parking_id == parking_id))
    if existing is None:
        existing = GuideParkingLink(id=str(uuid4()), guide_user_id=current_user.id, parking_id=parking_id, status='pending')
        db.add(existing)
        await db.commit()
    return {'parking_id': parking_id, 'status': existing.status}


@router.put('/parking-management/{parking_id}/guide-offer')
async def update_guide_offer(
    parking_id: str,
    data: GuideCommissionRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_parking_partner(db, current_user)
    await _ensure_partner_feature(db, current_user, 'guide_affiliations')
    parking = await db.scalar(select(Parking).where(Parking.id == parking_id, Parking.tenant_id == current_user.tenant_id))
    if parking is None:
        raise HTTPException(status_code=404, detail='Parking not found')
    terms = data.terms if data.terms is not None else (
        json.loads(parking.guide_commission_terms)
        if parking.guide_commission_terms
        else {'long_term': {'commission_type': data.commission_type, 'commission_value': data.commission_value}}
    )
    for period, term in terms.items():
        if period not in {'daily', 'weekly', 'monthly', 'long_term'} or term.get('commission_type') not in {'percentage', 'fixed'}:
            raise HTTPException(status_code=422, detail='Invalid commission offer')
        value = float(term.get('commission_value', 0))
        if value < 0 or (term.get('commission_type') == 'percentage' and value > 100):
            raise HTTPException(status_code=422, detail='Invalid commission offer value')
    accepts_affiliates = data.accepts_affiliates if data.accepts_affiliates is not None else parking.accepts_guide_affiliates
    required_periods = {'daily', 'weekly', 'monthly', 'long_term'}
    if accepts_affiliates and (
        set(terms) != required_periods
        or any(float(term.get('commission_value', 0)) <= 0 for term in terms.values())
    ):
        raise HTTPException(
            status_code=422,
            detail='Configure a positive affiliate commission for every parking plan before accepting affiliates',
        )
    parking.guide_commission_terms = json.dumps(terms)
    if data.accepts_affiliates is not None:
        parking.accepts_guide_affiliates = accepts_affiliates
    await db.commit()
    return {
        'parking_id': parking.id,
        'accepts_affiliates': parking.accepts_guide_affiliates,
        'offer_terms': terms,
    }


@router.get('/parking-management/{parking_id}/guide-offer')
async def get_guide_offer(
    parking_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_parking_partner(db, current_user)
    await _ensure_partner_feature(db, current_user, 'guide_affiliations')
    parking = await db.scalar(select(Parking).where(
        Parking.id == parking_id,
        Parking.tenant_id == current_user.tenant_id,
    ))
    if parking is None:
        raise HTTPException(status_code=404, detail='Parking not found')
    return {
        'parking_id': parking.id,
        'accepts_affiliates': parking.accepts_guide_affiliates,
        'offer_terms': json.loads(parking.guide_commission_terms) if parking.guide_commission_terms else {},
    }


@router.get('/guide/services')
async def list_guide_services(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    profile = await db.scalar(select(PartnerProfile).where(PartnerProfile.tenant_id == current_user.tenant_id))
    if current_user.role != UserRoleEnum.TOUR_GUIDE and (not profile or profile.service_type != 'tour_guide'):
        raise HTTPException(status_code=403, detail='Guide account required')
    await _ensure_partner_feature(db, current_user, 'services_management')
    services = (await db.scalars(select(GuideService).where(GuideService.guide_user_id == current_user.id).order_by(GuideService.created_at.desc()))).all()
    return [_guide_service_payload(service) for service in services]


@router.post('/guide/services', status_code=201)
async def create_guide_service(
    data: GuideServiceRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    profile = await db.scalar(select(PartnerProfile).where(PartnerProfile.tenant_id == current_user.tenant_id))
    if current_user.role != UserRoleEnum.TOUR_GUIDE and (not profile or profile.service_type != 'tour_guide'):
        raise HTTPException(status_code=403, detail='Guide account required')
    if not data.name.strip() or data.price < 0:
        raise HTTPException(status_code=422, detail='Invalid guide service')
    await _ensure_partner_feature(db, current_user, 'services_management')
    tenant_service_count = int(await db.scalar(
        select(func.count(GuideService.id)).join(User, User.id == GuideService.guide_user_id)
        .where(User.tenant_id == current_user.tenant_id)
    ) or 0)
    await _ensure_service_capacity(db, current_user.tenant_id, tenant_service_count + 1)
    service = GuideService(
        guide_user_id=current_user.id,
        name=data.name.strip(),
        description=data.description.strip() if data.description else None,
        price=data.price,
        duration_minutes=data.duration_minutes,
        schedule=json.dumps(data.schedule or {}),
        is_active=data.is_active,
    )
    db.add(service)
    await db.commit()
    await db.refresh(service)
    return _guide_service_payload(service)


@router.post('/guide/links/{link_id}/approve')
async def approve_guide_parking_link(
    link_id: str,
    data: GuideCommissionRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_parking_partner(db, current_user)
    await _ensure_partner_feature(db, current_user, 'guide_affiliations')
    if data.commission_type not in {'percentage', 'fixed'} or data.commission_value < 0:
        raise HTTPException(status_code=422, detail='Invalid commission terms')
    link = await db.scalar(select(GuideParkingLink).where(GuideParkingLink.id == link_id))
    if link is None:
        raise HTTPException(status_code=404, detail='Affiliation request not found')
    parking = await db.scalar(select(Parking).where(Parking.id == link.parking_id, Parking.tenant_id == current_user.tenant_id))
    if parking is None:
        raise HTTPException(status_code=403, detail='Parking does not belong to this partner')
    if not parking.accepts_guide_affiliates:
        raise HTTPException(status_code=409, detail='This partner is not accepting affiliates')
    if data.commission_type == 'percentage' and data.commission_value > 100:
        raise HTTPException(status_code=422, detail='Percentage commission cannot exceed 100')
    link.status = 'approved'
    link.commission_type = data.commission_type
    link.commission_value = str(data.commission_value)
    terms = data.terms or (json.loads(parking.guide_commission_terms) if parking.guide_commission_terms else {})
    for period, term in terms.items():
        if period not in {'daily', 'weekly', 'monthly', 'long_term'}:
            raise HTTPException(status_code=422, detail='Invalid commission period')
        if term.get('commission_type') not in {'percentage', 'fixed'} or float(term.get('commission_value', 0)) < 0:
            raise HTTPException(status_code=422, detail='Invalid commission period value')
        if term.get('commission_type') == 'percentage' and float(term.get('commission_value', 0)) > 100:
            raise HTTPException(status_code=422, detail='Percentage commission cannot exceed 100')
    link.commission_terms = json.dumps(terms) if terms else None
    await db.commit()
    return {
        'id': link.id,
        'parking_id': link.parking_id,
        'status': link.status,
        'commission_type': link.commission_type,
        'commission_value': float(link.commission_value),
        'commission_terms': terms,
    }


@router.get('/guide/requests')
async def list_guide_requests(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_parking_partner(db, current_user)
    await _ensure_partner_feature(db, current_user, 'guide_affiliations')
    result = await db.execute(
        select(GuideParkingLink, User, Parking)
        .join(User, User.id == GuideParkingLink.guide_user_id)
        .join(Parking, Parking.id == GuideParkingLink.parking_id)
        .where(Parking.tenant_id == current_user.tenant_id)
        .order_by(GuideParkingLink.created_at.desc())
    )
    return [
        {
            'id': link.id,
            'guide_name': guide.name,
            'guide_email': guide.email,
            'parking_id': parking.id,
            'parking_name': parking.name,
            'status': link.status,
            'commission_type': link.commission_type,
            'commission_value': float(link.commission_value) if link.commission_value else None,
            'commission_terms': json.loads(link.commission_terms) if link.commission_terms else {},
        }
        for link, guide, parking in result.all()
    ]


@router.get('/guide/dashboard')
async def guide_dashboard(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    if current_user.role != UserRoleEnum.TOUR_GUIDE:
        raise HTTPException(status_code=403, detail='Guide account required')
    await _ensure_partner_feature(db, current_user, 'dashboard')
    indications = await db.scalar(select(func.count(Reservation.id)).where(Reservation.guide_user_id == current_user.id)) or 0
    completed_indications = await db.scalar(select(func.count(Reservation.id)).where(
        Reservation.guide_user_id == current_user.id,
        Reservation.status == 'completed',
    )) or 0
    pending_indications = await db.scalar(select(func.count(Reservation.id)).where(
        Reservation.guide_user_id == current_user.id,
        Reservation.status.notin_(['completed', 'cancelled', 'expired']),
    )) or 0
    reviews = (await db.scalars(select(GuideReview).where(GuideReview.guide_user_id == current_user.id))).all()
    average = round(sum(float(review.rating) for review in reviews) / len(reviews), 2) if reviews else 0
    payout = await db.scalar(select(func.coalesce(func.sum(Reservation.guide_payout_amount), 0)).where(
        Reservation.guide_user_id == current_user.id,
        Reservation.status == 'completed',
    )) or 0
    return {
        'indications': indications,
        'completed_indications': completed_indications,
        'pending_indications': pending_indications,
        'rating': average,
        'review_count': len(reviews),
        'total_payout': round(float(payout), 2),
    }


@router.post('/guide/reviews/{reservation_id}')
async def review_guide(
    reservation_id: str,
    data: GuideReviewRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    if not 1 <= data.rating <= 5:
        raise HTTPException(status_code=422, detail='Rating must be between 1 and 5')
    reservation = await db.scalar(select(Reservation).where(Reservation.id == reservation_id, Reservation.user_id == current_user.id))
    if reservation is None or reservation.guide_user_id is None or reservation.status not in {'checked_out', 'completed'}:
        raise HTTPException(status_code=422, detail='Only completed guide reservations can be reviewed')
    existing = await db.scalar(select(GuideReview).where(GuideReview.reservation_id == reservation_id))
    if existing:
        raise HTTPException(status_code=409, detail='Reservation already reviewed')
    review = GuideReview(guide_user_id=reservation.guide_user_id, reservation_id=reservation.id, customer_user_id=current_user.id, rating=str(data.rating), comment=data.comment)
    db.add(review)
    await db.commit()
    return {'rating': data.rating, 'status': 'recorded'}


@router.get("/parking-map")
async def get_partner_parking_map(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_parking_staff(db, current_user)
    _require_operator_permission(current_user, 'parking_map.view')
    await _ensure_partner_feature(db, current_user, 'parking_operations')
    owned_query = select(Parking).where(Parking.tenant_id == current_user.tenant_id)
    if current_user.role == UserRoleEnum.OPERATOR:
        now = _now_schedule_local()
        assigned_ids = (await db.scalars(select(OperatorWorkShift.parking_id).where(
            OperatorWorkShift.operator_id == current_user.id,
            OperatorWorkShift.starts_at <= now,
            OperatorWorkShift.ends_at >= now,
        ))).all()
        owned_query = owned_query.where(Parking.id.in_(assigned_ids)) if assigned_ids else owned_query.where(Parking.id == "__none__")
    owned = (await db.scalars(owned_query.order_by(Parking.id).with_for_update())).all()
    for parking in owned:
        await expire_parking_reservations(db, parking)
    await db.commit()
    parkings = await ParkingManagementService.list_for_tenant(db, current_user.tenant_id)
    if current_user.role == UserRoleEnum.OPERATOR:
        allowed = {parking.id for parking in owned}
        parkings = [parking for parking in parkings if parking.id in allowed]
    if not parkings:
        return {"parkings": []}

    parking_ids = [parking.id for parking in parkings]
    reservations_result = await db.execute(
        select(Reservation, Vehicle, User)
        .join(Parking, Parking.id == Reservation.parking_id)
        .outerjoin(Vehicle, Vehicle.id == Reservation.vehicle_id)
        .outerjoin(User, User.id == Reservation.user_id)
        .where(Parking.tenant_id == current_user.tenant_id)
        .where(Reservation.parking_id.in_(parking_ids))
        .where(
            Reservation.status.in_(
                ["pre_reserved", "confirmed", "checked_in", "cancelled"]
            )
        )
        .order_by(Reservation.created_at.desc())
    )

    reservations_by_parking: dict[
        str, list[tuple[Reservation, Vehicle | None, User | None]]
    ] = {}
    for reservation, vehicle, customer in reservations_result.all():
        reservations_by_parking.setdefault(reservation.parking_id, []).append(
            (reservation, vehicle, customer)
        )

    return {
        "parkings": [
            _parking_layout_payload(
                parking,
                reservations_by_parking.get(parking.id or "", []),
            )
            for parking in parkings
        ]
    }


@router.post("/parking-map/{parking_id}/slots/{slot_code}/block")
async def toggle_parking_slot_block(
    parking_id: str,
    slot_code: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_parking_staff(db, current_user)
    parking = await db.get(Parking, parking_id)
    if parking is None or parking.tenant_id != current_user.tenant_id:
        raise HTTPException(status_code=404, detail="Estacionamento não encontrado")
    if current_user.role == UserRoleEnum.OPERATOR:
        await _ensure_operator_on_parking_shift(db, current_user.id, parking_id)
    blocked = set(json.loads(parking.blocked_spots or "[]"))
    status = "available"
    if slot_code in blocked:
        blocked.remove(slot_code)
    else:
        blocked.add(slot_code)
        status = "blocked"
    parking.blocked_spots = json.dumps(sorted(blocked))
    await db.commit()
    return {"slot_code": slot_code, "status": status}


@router.get("/customer-by-plate")
async def lookup_customer_by_plate(
    plate: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Consulta se a placa já existe no sistema e retorna dados do cliente para vincular na reserva."""
    await _ensure_parking_staff(db, current_user)
    clean = re.sub(r"[\s-]", "", plate).upper()
    if len(clean) < 7:
        return {"found": False}

    vehicle = await db.scalar(
        select(Vehicle)
        .where(func.upper(func.replace(func.replace(Vehicle.plate, "-", ""), " ", "")) == clean)
        .limit(1)
    )
    if vehicle is None:
        return {"found": False}

    owner = await db.get(User, vehicle.user_id)
    if owner is None:
        return {"found": False}

    return {
        "found": True,
        "user_id": owner.id,
        "customer_name": owner.name,
        "customer_phone": owner.phone,
        "customer_email": owner.email,
        "vehicle_id": vehicle.id,
        "vehicle_plate": vehicle.plate,
        "vehicle_model": f"{vehicle.brand or ''} {vehicle.model or ''}".strip(),
    }


@router.get("/reservations")
async def list_partner_reservations(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_parking_staff(db, current_user)
    _require_operator_permission(current_user, 'reservations.view')
    await _ensure_any_partner_feature(
        db, current_user,
        ('parking_operations', 'cash_management_basic', 'dashboard', 'financial_management'),
    )
    cancellation_actor = aliased(User)
    creator = aliased(User)
    reservation_query = select(Reservation, Parking, User, Vehicle, cancellation_actor.name, creator).join(Parking, Parking.id == Reservation.parking_id).outerjoin(User, User.id == Reservation.user_id).outerjoin(Vehicle, Vehicle.id == Reservation.vehicle_id).outerjoin(cancellation_actor, cancellation_actor.id == Reservation.cancelled_by_user_id).outerjoin(creator, creator.id == Reservation.created_by_user_id).where(Parking.tenant_id == current_user.tenant_id)
    if current_user.role == UserRoleEnum.OPERATOR:
        now = _now_schedule_local()
        assigned_ids = (await db.scalars(select(OperatorWorkShift.parking_id).where(
            OperatorWorkShift.operator_id == current_user.id,
            OperatorWorkShift.starts_at <= now,
            OperatorWorkShift.ends_at >= now,
        ))).all()
        reservation_query = reservation_query.where(Reservation.parking_id.in_(assigned_ids)) if assigned_ids else reservation_query.where(Reservation.parking_id == "__none__")
    result = await db.execute(
        reservation_query.order_by(Reservation.created_at.desc())
    )

    payload = []
    for reservation, parking, customer, vehicle, cancelled_by_name, created_by in result.all():
        excess_minutes, excess_amount = calculate_checkout_excess(reservation, parking)
        payload.append({
            "id": reservation.id,
            "parking_name": parking.name,
            "service_type": "parking",
            "customer_name": customer.name if customer else ("Cliente avulso" if reservation.walk_in_plate else "Cliente nao informado"),
            "customer_phone": reservation.walk_in_phone or (customer.phone if customer else None),
            "created_by_name": created_by.name if created_by else None,
            "created_by_phone": created_by.phone if created_by else None,
            "vehicle_plate": vehicle.plate if vehicle else reservation.walk_in_plate,
            "vehicle_label": f"{vehicle.brand} {vehicle.model}" if vehicle else None,
            "status": reservation.status,
            "cancelled_by_user_id": reservation.cancelled_by_user_id,
            "cancelled_by_name": cancelled_by_name,
            "payment_status": reservation.payment_status,
            "notification_status": reservation.notification_status,
            "spot_type": reservation.spot_type,
            "pricing_plan": reservation.pricing_plan,
            "route_minutes": reservation.route_minutes,
            "hold_expires_at": _utc_iso(reservation.hold_expires_at),
            "base_amount": reservation.base_amount,
            "services_amount": reservation.services_amount,
            "platform_fee_amount": reservation.platform_fee_amount,
            "guide_user_id": reservation.guide_user_id,
            "guide_commission_amount": reservation.guide_commission_amount,
            "guide_platform_fee_amount": reservation.guide_platform_fee_amount,
            "guide_payout_amount": reservation.guide_payout_amount,
            "final_total": reservation.final_total,
            "checkout_excess_minutes": excess_minutes,
            "checkout_excess_amount": excess_amount,
            "checkout_grace_minutes": reservation.checkout_grace_minutes,
            "selected_services": _reservation_services(reservation),
            "created_at": _utc_iso(reservation.created_at),
        })
    return payload


@router.get('/financial-report')
async def get_partner_financial_report(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Finance Pro report: manager-only and protected by admin entitlement."""
    # Finance is a partner capability shared by parking, rental and sports
    # units; it must not be restricted to the legacy parking profile.
    await _ensure_partner_manager(db, current_user)
    await _ensure_partner_feature(db, current_user, 'financial_management')

    # Keep the two reservation fee sides explicit in every tourism ledger
    # row. Older homologation databases may not have fee records yet, so the
    # values safely fall back to zero until the administrator configures them.
    fee_rows = (await db.scalars(select(PlatformFee).where(
        PlatformFee.service_type.in_(('reservation_customer', 'reservation_partner')),
        PlatformFee.is_active.is_(True),
    ))).all()
    reservation_fee_rates = {
        row.service_type: float(row.percentage or 0) for row in fee_rows
    }
    # O relatório legado de reservas é específico do estacionamento. Parceiros
    # turísticos/locadoras usam o resumo consolidado e não devem receber o
    # erro "Parking partner required" ao abrir o Financeiro.
    has_parking = await db.scalar(select(Parking.id).where(
        Parking.tenant_id == current_user.tenant_id,
        Parking.is_active.is_(True),
    ).limit(1))
    if has_parking is None:
        return []
    return await list_partner_reservations(db, current_user)


@router.get('/financial/reservations')
async def list_financial_reservations(
    start_date: str | None = None,
    end_date: str | None = None,
    service_type: str | None = None,
    service_unit_id: str | None = None,
    limit: int = Query(default=100, ge=1, le=200),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Return a tenant-safe, normalized view of reservation revenue.

    The old ``financial-report`` endpoint is intentionally parking-only.  A
    consolidated finance screen must never query that legacy contract for a
    tourism, rental or sports partner, otherwise it either returns an empty
    result or leaks the wrong operational vocabulary into the UI.
    """
    await _ensure_partner_manager(db, current_user)
    await _ensure_partner_feature(db, current_user, 'financial_management')

    start_time = None
    end_time = None
    if start_date:
        try:
            start_time = _parse_financial_range_value(start_date)
        except ValueError:
            raise HTTPException(status_code=422, detail='Data inicial inválida')
    if end_date:
        try:
            end_time = _parse_financial_range_value(end_date, is_end=True)
        except ValueError:
            raise HTTPException(status_code=422, detail='Data final inválida')
    if start_time and end_time and end_time < start_time:
        raise HTTPException(status_code=422, detail='A data final deve ser posterior à data inicial')

    requested = service_type or 'all'
    if requested not in {'all', 'parking', 'vehicle_rental', 'sports_field', 'tourism', 'tourism_company'}:
        raise HTTPException(status_code=422, detail='Tipo de serviço financeiro inválido')

    items: list[dict] = []

    if requested in {'all', 'parking'}:
        query = (
            select(Reservation, Parking.name)
            .join(Parking, Parking.id == Reservation.parking_id)
            .where(Parking.tenant_id == current_user.tenant_id)
        )
        if service_unit_id:
            query = query.where(Parking.id == service_unit_id)
        if start_time:
            query = query.where(Reservation.created_at >= start_time)
        if end_time:
            query = query.where(Reservation.created_at <= end_time)
        for reservation, unit_name in (await db.execute(query)).all():
            amount = float(reservation.final_total or reservation.estimated_total or 0)
            received = amount if reservation.payment_status == 'paid' else 0.0
            items.append({
                'id': reservation.id,
                'reference': f'RES-{reservation.id[:8].upper()}',
                'service_type': 'parking',
                'service_name': 'Estacionamento',
                'unit_name': unit_name,
                'status': reservation.status,
                'payment_status': reservation.payment_status,
                'amount': round(amount, 2),
                'received_amount': round(received, 2),
                'created_at': _utc_iso(reservation.created_at),
            })

    if requested in {'all', 'vehicle_rental'}:
        query = (
            select(RentalReservation, RentalCompany.name)
            .join(RentalCompany, RentalCompany.id == RentalReservation.company_id)
            .where(RentalCompany.tenant_id == current_user.tenant_id)
        )
        if service_unit_id:
            query = query.where(RentalCompany.id == service_unit_id)
        if start_time:
            query = query.where(RentalReservation.created_at >= start_time)
        if end_time:
            query = query.where(RentalReservation.created_at <= end_time)
        for reservation, unit_name in (await db.execute(query)).all():
            amount = float(reservation.final_total or reservation.total_price or 0)
            received = amount if reservation.payment_status == 'paid' else 0.0
            if reservation.payment_status == 'reservation_fee_paid':
                received = float(reservation.reservation_fee_amount or 0)
            items.append({
                'id': reservation.id,
                'reference': f'LOC-{reservation.id[:8].upper()}',
                'service_type': 'vehicle_rental',
                'service_name': 'Locação de veículos',
                'unit_name': unit_name,
                'status': reservation.status,
                'payment_status': reservation.payment_status,
                'amount': round(amount, 2),
                'received_amount': round(received, 2),
                'created_at': _utc_iso(reservation.created_at),
            })

    if requested in {'all', 'sports_field'}:
        query = (
            select(SportsFieldReservation, SportsField.name, Parking.name)
            .join(SportsField, SportsField.id == SportsFieldReservation.field_id)
            .join(Parking, Parking.id == SportsFieldReservation.parking_id)
            .where(SportsFieldReservation.tenant_id == current_user.tenant_id)
        )
        if service_unit_id:
            query = query.where(SportsFieldReservation.parking_id == service_unit_id)
        if start_time:
            query = query.where(SportsFieldReservation.created_at >= start_time)
        if end_time:
            query = query.where(SportsFieldReservation.created_at <= end_time)
        for reservation, field_name, unit_name in (await db.execute(query)).all():
            amount = float(reservation.total_amount or 0)
            received = amount if reservation.payment_status == 'paid' else 0.0
            items.append({
                'id': reservation.id,
                'reference': f'QDR-{reservation.id[:8].upper()}',
                'service_type': 'sports_field',
                'service_name': 'Campos e quadras',
                'unit_name': f'{unit_name} · {field_name}',
                'status': reservation.status,
                'payment_status': reservation.payment_status,
                'amount': round(amount, 2),
                'received_amount': round(received, 2),
                'created_at': _utc_iso(reservation.created_at),
            })

    if requested in {'all', 'tourism', 'tourism_company'}:
        query = (
            select(TourismReservation, TourismUnit.name, TourismOffer.name)
            .join(TourismUnit, TourismUnit.id == TourismReservation.unit_id)
            .join(TourismOffer, TourismOffer.id == TourismReservation.offer_id)
            .where(TourismReservation.tenant_id == current_user.tenant_id)
        )
        if service_unit_id:
            query = query.where(TourismUnit.id == service_unit_id)
        if start_time:
            query = query.where(TourismReservation.created_at >= start_time)
        if end_time:
            query = query.where(TourismReservation.created_at <= end_time)
        for reservation, unit_name, offer_name in (await db.execute(query)).all():
            amount = float(reservation.agreed_amount or 0)
            received = float(reservation.amount_paid or 0)
            customer_fee = round(
                amount * reservation_fee_rates.get('reservation_customer', 0) / 100,
                2,
            )
            partner_fee = round(
                amount * reservation_fee_rates.get('reservation_partner', 0) / 100,
                2,
            )
            items.append({
                'id': reservation.id,
                'reference': reservation.reservation_number or f'TUR-{reservation.id[:8].upper()}',
                'service_type': 'tourism_company',
                'service_name': 'Serviços turísticos',
                'unit_name': f'{unit_name} · {offer_name}',
                'status': reservation.status,
                'payment_status': reservation.payment_status,
                'amount': round(amount, 2),
                'received_amount': round(received, 2),
                'offer_name': offer_name,
                'gross_amount': round(amount, 2),
                'provider_payout_amount': round(float(reservation.provider_payout_amount or 0), 2),
                'agency_revenue': round(float(reservation.agency_commission_amount or 0), 2),
                'affiliate_commission_amount': round(float(reservation.affiliate_commission_amount or 0), 2),
                'operator_commission_amount': round(float(reservation.operator_commission_amount or 0), 2),
                'customer_fee_amount': customer_fee,
                'partner_fee_amount': partner_fee,
                'platform_fee_amount': round(customer_fee + partner_fee, 2),
                'payment_method': reservation.payment_mode,
                'created_at': _utc_iso(reservation.created_at),
            })

    items.sort(key=lambda item: item['created_at'] or '', reverse=True)
    return {
        'items': items[:limit],
        'total': len(items),
        'filters': {
            'service_type': service_type,
            'start_date': start_date,
            'end_date': end_date,
            'service_unit_id': service_unit_id,
        },
    }


@router.get('/financial-summary')
async def get_partner_financial_summary(
    period_days: int | None = None,
    start_date: str | None = None,
    end_date: str | None = None,
    parking_id: str | None = None,
    rental_company_id: str | None = None,
    service_type: str | None = None,
    service_unit_id: str | None = None,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Aggregated financial summary separating parking, convenience and manual entries.
    Defaults to the current month if no period or dates are specified.
    """
    # The summary is consolidated by tenant and can be filtered by service.
    # Rental managers therefore use the same endpoint as parking managers.
    await _ensure_partner_manager(db, current_user)
    await _ensure_partner_feature(db, current_user, 'financial_management')

    now = datetime.utcnow()
    start_time = None
    end_time = None

    if start_date and end_date:
        try:
            start_time = _parse_financial_range_value(start_date)
            end_time = _parse_financial_range_value(end_date, is_end=True)
        except Exception:
            start_time = None
            end_time = None

    if start_time is None and period_days is not None and period_days > 0:
        start_time = now - timedelta(days=period_days)
        end_time = now
    elif start_time is None and (period_days is None or period_days == 30):
        # Default: Sempre o Mês Atual
        start_time = datetime(now.year, now.month, 1, 0, 0, 0)
        if now.month == 12:
            end_time = datetime(now.year + 1, 1, 1, 23, 59, 59)
        else:
            end_time = datetime(now.year, now.month + 1, 1, 0, 0, 0) - timedelta(seconds=1)

    # 1. Parking / Reservations query
    res_query = (
        select(Reservation)
        .join(Parking, Parking.id == Reservation.parking_id)
        .where(Parking.tenant_id == current_user.tenant_id)
    )
    if parking_id:
        res_query = res_query.where(Reservation.parking_id == parking_id)
    if service_unit_id:
        res_query = res_query.where(Reservation.parking_id == service_unit_id)
    if start_time:
        res_query = res_query.where(Reservation.created_at >= start_time)
    if end_time:
        res_query = res_query.where(Reservation.created_at <= end_time)

    # A service report must never leak legacy parking values into another
    # module.  `None`/`all` is the only consolidated mode.
    include_parking = service_type in (None, "all", "parking")
    reservations = (await db.scalars(res_query)).all() if include_parking else []

    parking_paid = [r for r in reservations if r.payment_status == 'paid']
    parking_refunded = [r for r in reservations if r.payment_status in ('refunded', 'refunded_pending')]
    parking_cancelled = [r for r in reservations if r.status == 'cancelled']

    parking_revenue = sum(r.final_total or 0 for r in parking_paid)
    parking_refunds = sum(r.final_total or 0 for r in parking_refunded)
    def reservation_platform_total(row) -> float:
        snapshot = getattr(row, "platform_fee_snapshot", None)
        if snapshot:
            try:
                items = json.loads(snapshot)
                partner_items = [
                    item for item in items
                    if item.get("service_type") == "reservation_partner"
                    or str(item.get("service_type", "")).endswith("_partner")
                ]
                if partner_items:
                    return round(sum(float(item.get("fee_amount", 0)) for item in partner_items), 2)
                return round(sum(float(item.get("fee_amount", 0)) for item in items), 2)
            except (TypeError, ValueError, json.JSONDecodeError):
                pass
        return float(getattr(row, "platform_fee_amount", 0) or 0)

    parking_fees = sum(reservation_platform_total(r) for r in parking_paid)
    parking_net = round(parking_revenue - parking_refunds - parking_fees, 2)

    # 2. Rental reservations query (kept separate from parking units)
    rental_query = (
        select(RentalReservation)
        .join(RentalCompany, RentalCompany.id == RentalReservation.company_id)
        .where(RentalCompany.tenant_id == current_user.tenant_id)
    )
    if rental_company_id:
        rental_query = rental_query.where(RentalReservation.company_id == rental_company_id)
    if service_unit_id:
        rental_query = rental_query.where(RentalReservation.company_id == service_unit_id)
    if start_time:
        rental_query = rental_query.where(RentalReservation.created_at >= start_time)
    if end_time:
        rental_query = rental_query.where(RentalReservation.created_at <= end_time)
    include_rental = service_type in (None, "all", "vehicle_rental")
    rental_reservations = (await db.scalars(rental_query)).all() if include_rental else []
    rental_paid = [r for r in rental_reservations if r.payment_status in {"paid", "reservation_fee_paid"}]
    rental_refunded = [r for r in rental_reservations if r.payment_status in ("refunded", "refunded_pending")]
    rental_cancelled = [r for r in rental_reservations if r.status == "cancelled"]
    rental_revenue = sum(float(r.payment_total_amount or r.final_total or r.total_price or 0) for r in rental_paid)
    rental_refunds = sum(float(r.payment_total_amount or r.final_total or r.total_price or 0) for r in rental_refunded)
    rental_fees = sum(reservation_platform_total(r) for r in rental_paid)
    rental_affiliate = sum(float(r.affiliate_commission_amount or 0) for r in rental_paid)
    rental_operator = sum(float(r.operator_commission_amount or 0) for r in rental_paid)
    rental_net = round(rental_revenue - rental_refunds - rental_fees - rental_affiliate - rental_operator, 2)

    sports_query = select(SportsFieldReservation).where(
        SportsFieldReservation.tenant_id == current_user.tenant_id,
    )
    if start_time:
        sports_query = sports_query.where(SportsFieldReservation.created_at >= start_time)
    if end_time:
        sports_query = sports_query.where(SportsFieldReservation.created_at <= end_time)
    if service_unit_id:
        sports_query = sports_query.where(SportsFieldReservation.parking_id == service_unit_id)
    include_sports = service_type in (None, "all", "sports_field")
    sports_reservations = (await db.scalars(sports_query)).all() if include_sports else []
    sports_paid = [r for r in sports_reservations if r.payment_status == "paid"]
    sports_cancelled = [r for r in sports_reservations if r.status == "cancelled"]
    sports_revenue = sum(float(r.total_amount or 0) for r in sports_paid)
    sports_net = round(sports_revenue, 2)

    tourism_query = select(TourismReservation).where(
        TourismReservation.tenant_id == current_user.tenant_id,
    )
    if start_time:
        tourism_query = tourism_query.where(TourismReservation.created_at >= start_time)
    if end_time:
        tourism_query = tourism_query.where(TourismReservation.created_at <= end_time)
    if service_unit_id:
        tourism_query = tourism_query.where(TourismReservation.unit_id == service_unit_id)
    include_tourism = service_type in (None, "all", "tourism", "tourism_company")
    tourism_reservations = (await db.scalars(tourism_query)).all() if include_tourism else []
    tourism_paid = [r for r in tourism_reservations if r.payment_status == "paid"]
    tourism_partial = [r for r in tourism_reservations if r.payment_status == "partial"]
    tourism_cancelled = [r for r in tourism_reservations if r.status in {"cancelled", "expired"}]
    tourism_pre = [r for r in tourism_reservations if r.status in {"pending_whatsapp", "pending_payment", "waitlist"}]
    # Finance must report money actually received. A partial payment is a
    # legitimate movement and cannot vanish simply because the balance remains.
    # The persisted snapshot is gross for manual/establishment payments and
    # becomes the agency margin after a provider-confirmed app payment. This
    # keeps the report compatible with the MVP while avoiding a future double
    # count of the external provider's R$ 700,00 repasse.
    tourism_revenue = sum(float(r.financial_received_amount or r.amount_paid or r.agreed_amount or 0) for r in tourism_paid)
    tourism_revenue += sum(float(r.financial_received_amount or r.amount_paid or 0) for r in tourism_partial)
    tourism_affiliate = sum(float(r.affiliate_commission_amount or 0) for r in tourism_paid)
    tourism_operator = sum(float(r.operator_commission_amount or 0) for r in tourism_paid)
    tourism_net = round(tourism_revenue - tourism_affiliate - tourism_operator, 2)
    tourism_gross_sales = sum(float(r.agreed_amount or 0) for r in tourism_paid)
    tourism_provider_payout = sum(float(r.provider_payout_amount or 0) for r in tourism_paid)
    tourism_agency_revenue = sum(float(r.agency_commission_amount or 0) for r in tourism_paid)

    # 3. Convenience sales query
    conv_query = select(ParkingConvenienceSale).where(
        ParkingConvenienceSale.tenant_id == current_user.tenant_id
    )
    if service_type not in (None, "all"):
        conv_service_type = "tourism_company" if service_type == "tourism" else service_type
        conv_query = conv_query.where(ParkingConvenienceSale.service_type == conv_service_type)
    if parking_id:
        conv_query = conv_query.where(ParkingConvenienceSale.parking_id == parking_id)
    if service_unit_id:
        conv_query = conv_query.where(ParkingConvenienceSale.service_unit_id == service_unit_id)
    if start_time:
        conv_query = conv_query.where(ParkingConvenienceSale.created_at >= start_time)
    if end_time:
        conv_query = conv_query.where(ParkingConvenienceSale.created_at <= end_time)

    conv_sales = (await db.scalars(conv_query)).all()

    conv_completed = [s for s in conv_sales if getattr(s, 'status', 'completed') != 'cancelled']
    conv_cancelled = [s for s in conv_sales if getattr(s, 'status', 'completed') == 'cancelled']

    conv_revenue = sum(s.total_amount or 0 for s in conv_completed)
    conv_discounts = sum(getattr(s, 'discount_total', 0) or 0 for s in conv_completed)
    conv_cancelled_amount = sum(s.total_amount or 0 for s in conv_cancelled)
    conv_net = round(conv_revenue - conv_cancelled_amount, 2)

    # 4. Manual Financial Entries (Entradas e Saídas manuais por centro de custo)
    entries_query = select(FinancialEntry).where(
        FinancialEntry.tenant_id == current_user.tenant_id,
        FinancialEntry.status == "completed",
    )
    if start_time:
        entries_query = entries_query.where(FinancialEntry.entry_date >= start_time)
    if end_time:
        entries_query = entries_query.where(FinancialEntry.entry_date <= end_time)
    if service_type not in (None, "all"):
        entries_query = entries_query.where(FinancialEntry.service_type == service_type)
    if service_unit_id:
        entries_query = entries_query.where(FinancialEntry.service_unit_id == service_unit_id)

    manual_entries = (await db.scalars(entries_query)).all()
    manual_incomes = [e for e in manual_entries if e.entry_type == "income"]
    manual_expenses = [e for e in manual_entries if e.entry_type == "expense"]
    manual_income_total = sum(e.amount for e in manual_incomes)
    manual_expense_total = sum(e.amount for e in manual_expenses)

    # 5. Cash Bleeds (Sangrias de caixa realizadas)
    bleeds_query = select(PartnerCashBleed).where(PartnerCashBleed.tenant_id == current_user.tenant_id)
    if start_time:
        bleeds_query = bleeds_query.where(PartnerCashBleed.created_at >= start_time)
    if end_time:
        bleeds_query = bleeds_query.where(PartnerCashBleed.created_at <= end_time)
    cash_bleeds = (await db.scalars(bleeds_query)).all()
    cash_bleeds_total = sum(b.amount for b in cash_bleeds)

    # 6. Consolidated totals. Rental is intentionally additive and never
    # mixed into the parking/convenience buckets, so matrix/branch reports
    # can reconcile each service independently.
    total_gross = round(parking_revenue + rental_revenue + sports_revenue + tourism_revenue + conv_revenue + manual_income_total, 2)
    total_refunds = round(parking_refunds + rental_refunds + conv_cancelled_amount, 2)
    total_expenses = round(manual_expense_total, 2)
    total_affiliate_commissions = round(rental_affiliate + tourism_affiliate, 2)
    total_operator_commissions = round(rental_operator + tourism_operator, 2)
    total_platform_fees = round(parking_fees + rental_fees, 2)
    total_commissions = round(total_affiliate_commissions + total_operator_commissions, 2)
    total_net = round(total_gross - total_refunds - total_expenses - total_platform_fees - total_commissions, 2)

    return {
        "period_days": period_days,
        "start_date": start_time.isoformat() if start_time else None,
        "end_date": end_time.isoformat() if end_time else None,
        "is_current_month": start_time is not None and start_time.day == 1 and start_time.month == now.month and start_time.year == now.year,
        "parking": {
            "paid_count": len(parking_paid),
            "refunded_count": len(parking_refunded),
            "cancelled_count": len(parking_cancelled),
            "gross_revenue": round(parking_revenue, 2),
            "refunds_amount": round(parking_refunds, 2),
            "platform_fees": round(parking_fees, 2),
            "net_revenue": parking_net,
            "average_ticket": round(parking_revenue / len(parking_paid), 2) if parking_paid else 0.0,
        },
        "convenience": {
            "completed_count": len(conv_completed),
            "cancelled_count": len(conv_cancelled),
            "gross_revenue": round(conv_revenue, 2),
            "discounts_given": round(conv_discounts, 2),
            "cancelled_amount": round(conv_cancelled_amount, 2),
            "net_revenue": conv_net,
            "average_ticket": round(conv_revenue / len(conv_completed), 2) if conv_completed else 0.0,
        },
        "rental": {
            "paid_count": len(rental_paid),
            "refunded_count": len(rental_refunded),
            "cancelled_count": len(rental_cancelled),
            "gross_revenue": round(rental_revenue, 2),
            "refunds_amount": round(rental_refunds, 2),
            "platform_fees": round(rental_fees, 2),
            "affiliate_commissions": round(rental_affiliate, 2),
            "operator_commissions": round(rental_operator, 2),
            "net_revenue": rental_net,
            "average_ticket": round(rental_revenue / len(rental_paid), 2) if rental_paid else 0.0,
        },
        "sports": {
            "paid_count": len(sports_paid),
            "cancelled_count": len(sports_cancelled),
            "gross_revenue": round(sports_revenue, 2),
            "net_revenue": sports_net,
            "average_ticket": round(sports_revenue / len(sports_paid), 2) if sports_paid else 0.0,
        },
        "tourism": {
            "paid_count": len(tourism_paid),
            "partial_count": len(tourism_partial),
            "pre_reservation_count": len(tourism_pre),
            "cancelled_count": len(tourism_cancelled),
            "gross_revenue": round(tourism_revenue, 2),
            "gross_sales": round(tourism_gross_sales, 2),
            "provider_payout": round(tourism_provider_payout, 2),
            "agency_revenue": round(tourism_agency_revenue, 2),
            "affiliate_commissions": round(tourism_affiliate, 2),
            "operator_commissions": round(tourism_operator, 2),
            "net_revenue": tourism_net,
            "average_ticket": round(tourism_revenue / len(tourism_paid), 2) if tourism_paid else 0.0,
        },
        "manual_entries": {
            "income_count": len(manual_incomes),
            "expense_count": len(manual_expenses),
            "income_total": round(manual_income_total, 2),
            "expense_total": round(manual_expense_total, 2),
            "cash_bleeds_total": round(cash_bleeds_total, 2),
            "bleeds_count": len(cash_bleeds),
        },
        "consolidated": {
            "total_gross_revenue": total_gross,
            "total_refunds": total_refunds,
            "total_expenses": total_expenses,
            "total_platform_fees": total_platform_fees,
            "total_commissions": total_commissions,
            "total_affiliate_commissions": total_affiliate_commissions,
            "total_operator_commissions": total_operator_commissions,
            "total_net_revenue": total_net,
            "cash_bleeds_total": round(cash_bleeds_total, 2),
            "total_operations": len(parking_paid) + len(rental_paid) + len(sports_paid) + len(tourism_paid) + len(conv_completed) + len(manual_entries),
        },
        "filters": {
            "service_type": service_type,
            "parking_id": parking_id,
            "rental_company_id": rental_company_id,
            "service_unit_id": service_unit_id,
        },
    }


# ============================================================================
# CENTROS DE CUSTO & LANÇAMENTOS FINANCEIROS
# ============================================================================

DEFAULT_COST_CENTERS = [
    {"name": "Operacional & Pátio", "code": "CC-01", "type": "both"},
    {"name": "Manutenção & Reparos", "code": "CC-02", "type": "expense"},
    {"name": "Insumos & Limpeza", "code": "CC-03", "type": "expense"},
    {"name": "Energia & Concessionárias", "code": "CC-04", "type": "expense"},
    {"name": "Folha de Pagamento & Pessoal", "code": "CC-05", "type": "expense"},
    {"name": "Marketing & Divulgação", "code": "CC-06", "type": "expense"},
    {"name": "Receitas Avulsas & Parcerias", "code": "CC-07", "type": "revenue"},
]


@router.get('/financial/cost-centers')
async def list_cost_centers(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_partner_manager(db, current_user)
    await _ensure_partner_feature(db, current_user, 'financial_management')

    rows = (await db.scalars(
        select(FinancialCostCenter)
        .where(
            FinancialCostCenter.tenant_id == current_user.tenant_id,
            FinancialCostCenter.is_active.is_(True),
        )
        .order_by(FinancialCostCenter.code, FinancialCostCenter.name)
    )).all()

    if not rows:
        # Auto-semeia centros de custo padrão para o parceiro
        for item in DEFAULT_COST_CENTERS:
            cc = FinancialCostCenter(
                tenant_id=current_user.tenant_id,
                name=item["name"],
                code=item["code"],
                type=item["type"],
                is_active=True,
            )
            db.add(cc)
        await db.commit()
        rows = (await db.scalars(
            select(FinancialCostCenter)
            .where(
                FinancialCostCenter.tenant_id == current_user.tenant_id,
                FinancialCostCenter.is_active.is_(True),
            )
            .order_by(FinancialCostCenter.code, FinancialCostCenter.name)
        )).all()

    return [
        {
            "id": r.id,
            "name": r.name,
            "code": r.code,
            "type": r.type,
            "parking_id": r.parking_id,
            "is_active": r.is_active,
        }
        for r in rows
    ]


@router.post('/financial/cost-centers', status_code=201)
async def create_cost_center(
    data: CostCenterRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_partner_manager(db, current_user)
    await _ensure_partner_feature(db, current_user, 'financial_management')

    row = FinancialCostCenter(
        tenant_id=current_user.tenant_id,
        parking_id=data.parking_id,
        name=data.name.strip(),
        code=data.code.strip() if data.code else None,
        type=data.type,
        is_active=True,
    )
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return {
        "id": row.id,
        "name": row.name,
        "code": row.code,
        "type": row.type,
        "parking_id": row.parking_id,
        "is_active": row.is_active,
    }


@router.delete('/financial/cost-centers/{cost_center_id}', status_code=204)
async def deactivate_cost_center(
    cost_center_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_partner_manager(db, current_user)
    await _ensure_partner_feature(db, current_user, 'financial_management')
    row = await db.scalar(
        select(FinancialCostCenter).where(
            FinancialCostCenter.id == cost_center_id,
            FinancialCostCenter.tenant_id == current_user.tenant_id,
        )
    )
    if row is None:
        raise HTTPException(status_code=404, detail="Centro de custo não encontrado")
    row.is_active = False
    await db.commit()


@router.get('/financial/accounts')
async def list_financial_accounts(
    service_type: str | None = None,
    service_unit_id: str | None = None,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """List active partner accounts without exposing another tenant's ledger."""
    await _ensure_partner_manager(db, current_user)
    await _ensure_partner_feature(db, current_user, 'financial_management')
    query = select(FinancialAccount).where(
        FinancialAccount.tenant_id == current_user.tenant_id,
        FinancialAccount.is_active.is_(True),
    )
    if service_type:
        query = query.where(FinancialAccount.service_type == service_type)
    if service_unit_id:
        query = query.where(FinancialAccount.service_unit_id == service_unit_id)
    rows = (await db.scalars(query.order_by(FinancialAccount.name))).all()
    return [{
        'id': row.id,
        'name': row.name,
        'account_type': row.account_type,
        'opening_balance': round(float(row.opening_balance or 0), 2),
        'service_type': row.service_type,
        'service_unit_id': row.service_unit_id,
        'is_active': bool(row.is_active),
    } for row in rows]


@router.post('/financial/accounts', status_code=201)
async def create_financial_account(
    data: FinancialAccountRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_partner_manager(db, current_user)
    await _ensure_partner_feature(db, current_user, 'financial_management')
    duplicate = await db.scalar(select(FinancialAccount.id).where(
        FinancialAccount.tenant_id == current_user.tenant_id,
        func.lower(FinancialAccount.name) == data.name.strip().lower(),
        FinancialAccount.is_active.is_(True),
    ))
    if duplicate:
        raise HTTPException(status_code=409, detail='Já existe uma conta financeira ativa com este nome')
    row = FinancialAccount(
        tenant_id=current_user.tenant_id,
        name=data.name.strip(),
        account_type=data.account_type,
        opening_balance=round(float(data.opening_balance), 2),
        service_type=data.service_type,
        service_unit_id=data.service_unit_id,
        is_active=True,
    )
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return {
        'id': row.id,
        'name': row.name,
        'account_type': row.account_type,
        'opening_balance': row.opening_balance,
        'service_type': row.service_type,
        'service_unit_id': row.service_unit_id,
        'is_active': row.is_active,
    }


@router.delete('/financial/accounts/{account_id}', status_code=204)
async def deactivate_financial_account(
    account_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_partner_manager(db, current_user)
    await _ensure_partner_feature(db, current_user, 'financial_management')
    row = await db.scalar(select(FinancialAccount).where(
        FinancialAccount.id == account_id,
        FinancialAccount.tenant_id == current_user.tenant_id,
    ))
    if row is None:
        raise HTTPException(status_code=404, detail='Conta financeira não encontrada')
    row.is_active = False
    await db.commit()


@router.get('/financial/entries')
async def list_financial_entries(
    start_date: str | None = None,
    end_date: str | None = None,
    entry_type: str | None = None,
    cost_center_id: str | None = None,
    service_unit_id: str | None = None,
    service_type: str | None = None,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_partner_manager(db, current_user)
    await _ensure_partner_feature(db, current_user, 'financial_management')

    now = datetime.utcnow()
    if start_date and end_date:
        try:
            start_time = _parse_financial_range_value(start_date)
            end_time = _parse_financial_range_value(end_date, is_end=True)
        except Exception:
            start_time = datetime(now.year, now.month, 1)
            end_time = datetime(now.year, now.month + 1, 1) if now.month < 12 else datetime(now.year + 1, 1, 1)
    else:
        # Default: mês atual
        start_time = datetime(now.year, now.month, 1, 0, 0, 0)
        end_time = datetime(now.year, now.month + 1, 1, 0, 0, 0) if now.month < 12 else datetime(now.year + 1, 1, 1, 0, 0, 0)

    query = (
        select(
            FinancialEntry,
            FinancialCostCenter.name,
            FinancialCostCenter.code,
            FinancialAccount.name,
            FinancialAccount.account_type,
        )
        .outerjoin(FinancialCostCenter, FinancialCostCenter.id == FinancialEntry.cost_center_id)
        .outerjoin(FinancialAccount, FinancialAccount.id == FinancialEntry.account_id)
        .where(
            FinancialEntry.tenant_id == current_user.tenant_id,
            FinancialEntry.entry_date >= start_time,
            FinancialEntry.entry_date <= end_time,
        )
        .order_by(FinancialEntry.entry_date.desc())
    )
    if entry_type:
        query = query.where(FinancialEntry.entry_type == entry_type)
    if cost_center_id:
        query = query.where(FinancialEntry.cost_center_id == cost_center_id)
    if service_unit_id:
        query = query.where(FinancialEntry.service_unit_id == service_unit_id)

    rows = (await db.execute(query)).all()
    entries = [
        {
            "id": entry.id,
            "entry_type": entry.entry_type,
            "category": entry.category,
            "description": entry.description,
            "amount": entry.amount,
            "payment_method": entry.payment_method,
            "account_id": entry.account_id,
            "account_name": account_name or entry.account_name,
            "account_type": account_type,
            "service_type": entry.service_type,
            "service_unit_id": entry.service_unit_id,
            "entry_date": entry.entry_date.isoformat() if entry.entry_date else None,
            "status": entry.status,
            "notes": entry.notes,
            "cost_center_id": entry.cost_center_id,
            "cost_center_name": cc_name or "Geral",
            "cost_center_code": cc_code or "-",
            "created_by_id": entry.created_by_id,
            "created_by_name": entry.created_by_name,
            "employee_id": entry.employee_id,
            "employee_name": entry.employee_name,
        }
        for entry, cc_name, cc_code, account_name, account_type in rows
    ]

    # Reservation and POS movements are part of the same cash-book view as
    # manual entries. They remain explicitly tagged so the UI can distinguish
    # an operational movement from a manually entered expense/income.
    def in_range(value):
        return value is not None and start_time <= value <= end_time

    def add_operational(**item):
        if entry_type and item['entry_type'] != entry_type:
            return
        if service_type and item.get('service_type') != service_type:
            return
        if service_unit_id and item.get('service_unit_id') != service_unit_id:
            return
        entries.append(item)

    parking_rows = (await db.execute(
        select(Reservation, Parking.name)
        .join(Parking, Parking.id == Reservation.parking_id)
        .where(Parking.tenant_id == current_user.tenant_id)
    )).all()
    for reservation, unit_name in parking_rows:
        if not in_range(reservation.created_at):
            continue
        add_operational(
            id=f'reservation:{reservation.id}', entry_type='income',
            category='Reserva', description=f'Estacionamento · {unit_name}',
            amount=float(reservation.final_total or reservation.estimated_total or 0),
            payment_method=getattr(reservation, 'payment_method', None),
            service_type='parking', service_unit_id=reservation.parking_id,
            entry_date=reservation.created_at.isoformat() if reservation.created_at else None,
            status=reservation.payment_status, source='reservation',
            reservation_id=reservation.id,
        )

    rental_rows = (await db.execute(
        select(RentalReservation, RentalCompany.name)
        .join(RentalCompany, RentalCompany.id == RentalReservation.company_id)
        .where(RentalCompany.tenant_id == current_user.tenant_id)
    )).all()
    for reservation, unit_name in rental_rows:
        if not in_range(reservation.created_at):
            continue
        add_operational(
            id=f'rental:{reservation.id}', entry_type='income',
            category='Reserva', description=f'Locação · {unit_name}',
            amount=float(reservation.payment_total_amount or reservation.final_total or reservation.total_price or 0),
            payment_method=getattr(reservation, 'payment_method', None),
            service_type='vehicle_rental', service_unit_id=reservation.company_id,
            entry_date=reservation.created_at.isoformat() if reservation.created_at else None,
            status=reservation.payment_status, source='reservation',
            reservation_id=reservation.id,
        )

    sports_rows = (await db.execute(
        select(SportsFieldReservation, SportsField.name)
        .join(SportsField, SportsField.id == SportsFieldReservation.field_id)
        .where(SportsFieldReservation.tenant_id == current_user.tenant_id)
    )).all()
    for reservation, field_name in sports_rows:
        if not in_range(reservation.created_at):
            continue
        add_operational(
            id=f'sports:{reservation.id}', entry_type='income',
            category='Reserva', description=f'Campo/quadra · {field_name}',
            amount=float(reservation.total_amount or 0),
            payment_method=getattr(reservation, 'payment_method', None),
            service_type='sports_field', service_unit_id=reservation.parking_id,
            entry_date=reservation.created_at.isoformat() if reservation.created_at else None,
            status=reservation.payment_status, source='reservation',
            reservation_id=reservation.id,
        )

    tourism_rows = (await db.execute(
        select(TourismReservation, TourismUnit.name, TourismOffer.name)
        .join(TourismUnit, TourismUnit.id == TourismReservation.unit_id)
        .join(TourismOffer, TourismOffer.id == TourismReservation.offer_id)
        .where(TourismReservation.tenant_id == current_user.tenant_id)
    )).all()
    for reservation, unit_name, offer_name in tourism_rows:
        if not in_range(reservation.created_at):
            continue
        gross_amount = float(reservation.agreed_amount or 0)
        provider_payout = float(reservation.provider_payout_amount or 0)
        affiliate_commission = float(reservation.affiliate_commission_amount or 0)
        operator_commission = float(reservation.operator_commission_amount or 0)
        add_operational(
            id=f'tourism:{reservation.id}', entry_type='income',
            category='Reserva turística', description=f'{offer_name} · {unit_name}',
            amount=gross_amount,
            payment_method=reservation.payment_mode,
            service_type='tourism_company', service_unit_id=reservation.unit_id,
            entry_date=reservation.created_at.isoformat() if reservation.created_at else None,
            status=reservation.payment_status, source='reservation',
            reservation_id=reservation.id, provider_payout_amount=float(reservation.provider_payout_amount or 0),
            agency_revenue=float(reservation.agency_commission_amount or 0),
            affiliate_commission_amount=float(reservation.affiliate_commission_amount or 0),
            operator_commission_amount=float(reservation.operator_commission_amount or 0),
        )
        if provider_payout > 0:
            add_operational(
                id=f'tourism:{reservation.id}:provider-payout', entry_type='expense',
                category='Repasse ao executor', description=f'{offer_name} · {unit_name}',
                amount=provider_payout, payment_method=reservation.payment_mode,
                service_type='tourism_company', service_unit_id=reservation.unit_id,
                entry_date=reservation.created_at.isoformat() if reservation.created_at else None,
                status='paid' if reservation.payment_status == 'paid' else 'pending',
                source='reservation', reservation_id=reservation.id,
            )
        commission_total = affiliate_commission + operator_commission
        if commission_total > 0:
            add_operational(
                id=f'tourism:{reservation.id}:commissions', entry_type='expense',
                category='Comissões da reserva', description=f'{offer_name} · afiliado/operador',
                amount=commission_total, payment_method=reservation.payment_mode,
                service_type='tourism_company', service_unit_id=reservation.unit_id,
                entry_date=reservation.created_at.isoformat() if reservation.created_at else None,
                status='paid' if reservation.payment_status == 'paid' else 'pending',
                source='reservation', reservation_id=reservation.id,
                affiliate_commission_amount=affiliate_commission,
                operator_commission_amount=operator_commission,
            )

    sales = (await db.scalars(select(ParkingConvenienceSale).where(
        ParkingConvenienceSale.tenant_id == current_user.tenant_id,
    ))).all()
    for sale in sales:
        if not in_range(sale.created_at):
            continue
        add_operational(
            id=f'convenience:{sale.id}', entry_type='income',
            category='Venda PDV', description='Venda de conveniência',
            amount=float(sale.total_amount or 0), payment_method=getattr(sale, 'payment_method', None),
            service_type='convenience', service_unit_id=getattr(sale, 'service_unit_id', None) or getattr(sale, 'parking_id', None),
            entry_date=sale.created_at.isoformat() if sale.created_at else None,
            status=sale.status, source='convenience_sale', sale_id=sale.id,
        )

    entries.sort(key=lambda item: item.get('entry_date') or '', reverse=True)
    return entries


@router.post('/financial/entries', status_code=201)
async def create_financial_entry(
    data: FinancialEntryRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_partner_manager(db, current_user)
    await _ensure_partner_feature(db, current_user, 'financial_management')

    cost_center = None
    if data.cost_center_id:
        cost_center = await db.scalar(select(FinancialCostCenter).where(
            FinancialCostCenter.id == data.cost_center_id,
            FinancialCostCenter.tenant_id == current_user.tenant_id,
            FinancialCostCenter.is_active.is_(True),
        ))
        if cost_center is None:
            raise HTTPException(status_code=422, detail='Centro de custo inválido para esta empresa')

    account = await db.scalar(select(FinancialAccount).where(
        FinancialAccount.id == data.account_id,
        FinancialAccount.tenant_id == current_user.tenant_id,
        FinancialAccount.is_active.is_(True),
    ))
    if account is None:
        raise HTTPException(status_code=422, detail='Conta financeira inválida para esta empresa')

    employee = None
    if data.employee_id:
        employee = await db.scalar(select(User).where(
            User.id == data.employee_id,
            User.tenant_id == current_user.tenant_id,
            User.role.in_([UserRoleEnum.OPERATOR, UserRoleEnum.PARTNER_MANAGER]),
            User.deleted_at.is_(None),
        ))
        if employee is None:
            raise HTTPException(status_code=422, detail='Funcionário inválido para esta empresa')

    entry_date = data.entry_date or datetime.utcnow()
    entry = FinancialEntry(
        tenant_id=current_user.tenant_id,
        parking_id=data.parking_id,
        service_type=data.service_type,
        service_unit_id=data.service_unit_id,
        cost_center_id=data.cost_center_id,
        account_id=data.account_id,
        created_by_id=current_user.id,
        created_by_name=current_user.name,
        employee_id=employee.id if employee else None,
        employee_name=employee.name if employee else None,
        entry_type=data.entry_type,
        category=data.category.strip(),
        description=data.description.strip(),
        amount=round(data.amount, 2),
        payment_method=data.payment_method,
        account_name=account.name,
        entry_date=entry_date,
        status="completed",
        notes=data.notes.strip() if data.notes else None,
    )
    db.add(entry)
    await db.commit()
    await db.refresh(entry)

    return {
        "id": entry.id,
        "entry_type": entry.entry_type,
        "category": entry.category,
        "description": entry.description,
        "amount": entry.amount,
        "payment_method": entry.payment_method,
        "account_id": entry.account_id,
        "account_name": entry.account_name,
        "account_type": account.account_type,
        "service_type": entry.service_type,
        "service_unit_id": entry.service_unit_id,
        "entry_date": entry.entry_date.isoformat(),
        "status": entry.status,
        "cost_center_id": entry.cost_center_id,
        "cost_center_name": cost_center.name if cost_center else "Geral",
        "cost_center_code": cost_center.code if cost_center else "-",
        "created_by_id": entry.created_by_id,
        "created_by_name": entry.created_by_name,
        "employee_id": entry.employee_id,
        "employee_name": entry.employee_name,
    }


def _payroll_payload(row: FinancialPayrollRecord) -> dict:
    return {
        "id": row.id,
        "employee_id": row.employee_id,
        "employee_name": row.employee_name,
        "competence": row.competence,
        "gross_amount": round(float(row.gross_amount or 0), 2),
        "discounts_amount": round(float(row.discounts_amount or 0), 2),
        "net_amount": round(float(row.net_amount or 0), 2),
        "due_date": row.due_date.isoformat() if row.due_date else None,
        "paid_at": row.paid_at.isoformat() if row.paid_at else None,
        "status": row.status,
        "account_id": row.account_id,
        "cost_center_id": row.cost_center_id,
        "service_type": row.service_type,
        "service_unit_id": row.service_unit_id,
        "financial_entry_id": row.financial_entry_id,
        "notes": row.notes,
    }


@router.get('/financial/payroll')
async def list_payroll_records(
    competence: str | None = Query(default=None, pattern=r"^\d{4}-(0[1-9]|1[0-2])$"),
    status: str | None = Query(default=None, pattern=r"^(pending|paid|cancelled)$"),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """List payroll records without exposing another partner's employees."""
    await _ensure_partner_manager(db, current_user)
    await _ensure_partner_feature(db, current_user, 'financial_management')
    stmt = select(FinancialPayrollRecord).where(
        FinancialPayrollRecord.tenant_id == current_user.tenant_id,
        FinancialPayrollRecord.deleted_at.is_(None),
    )
    if competence:
        stmt = stmt.where(FinancialPayrollRecord.competence == competence)
    if status:
        stmt = stmt.where(FinancialPayrollRecord.status == status)
    rows = (await db.scalars(stmt.order_by(
        FinancialPayrollRecord.competence.desc(),
        FinancialPayrollRecord.due_date.desc(),
    ))).all()
    return [_payroll_payload(row) for row in rows]


@router.post('/financial/payroll', status_code=201)
async def create_payroll_record(
    data: PayrollRecordRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Create an amount payable.  It is not an expense until paid."""
    await _ensure_partner_manager(db, current_user)
    await _ensure_partner_feature(db, current_user, 'financial_management')
    if data.discounts_amount >= data.gross_amount:
        raise HTTPException(status_code=422, detail='Descontos devem ser menores que o valor bruto')
    account = await db.scalar(select(FinancialAccount).where(
        FinancialAccount.id == data.account_id,
        FinancialAccount.tenant_id == current_user.tenant_id,
        FinancialAccount.is_active.is_(True),
    ))
    if account is None:
        raise HTTPException(status_code=422, detail='Conta financeira inválida para esta empresa')
    cost_center_id = data.cost_center_id
    if cost_center_id:
        cost_center = await db.scalar(select(FinancialCostCenter).where(
            FinancialCostCenter.id == cost_center_id,
            FinancialCostCenter.tenant_id == current_user.tenant_id,
            FinancialCostCenter.is_active.is_(True),
        ))
        if cost_center is None:
            raise HTTPException(status_code=422, detail='Centro de custo inválido para esta empresa')
    employee_name = data.employee_name.strip()
    if data.employee_id:
        employee = await db.scalar(select(User).where(
            User.id == data.employee_id,
            User.tenant_id == current_user.tenant_id,
            User.deleted_at.is_(None),
        ))
        if employee is None:
            raise HTTPException(status_code=422, detail='Colaborador inválido para esta empresa')
        employee_name = employee.name
    row = FinancialPayrollRecord(
        tenant_id=current_user.tenant_id,
        employee_id=data.employee_id,
        employee_name=employee_name,
        competence=data.competence,
        gross_amount=round(data.gross_amount, 2),
        discounts_amount=round(data.discounts_amount, 2),
        net_amount=round(data.gross_amount - data.discounts_amount, 2),
        due_date=data.due_date,
        account_id=data.account_id,
        cost_center_id=cost_center_id,
        service_type=data.service_type,
        service_unit_id=data.service_unit_id,
        notes=data.notes.strip() if data.notes else None,
    )
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return _payroll_payload(row)


@router.post('/financial/payroll/{payroll_id}/pay')
async def pay_payroll_record(
    payroll_id: str,
    data: PayrollPaymentRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Settle a payroll record and write one idempotent cash-book expense."""
    await _ensure_partner_manager(db, current_user)
    await _ensure_partner_feature(db, current_user, 'financial_management')
    row = await db.scalar(select(FinancialPayrollRecord).where(
        FinancialPayrollRecord.id == payroll_id,
        FinancialPayrollRecord.tenant_id == current_user.tenant_id,
        FinancialPayrollRecord.deleted_at.is_(None),
    ).with_for_update())
    if row is None:
        raise HTTPException(status_code=404, detail='Folha não encontrada')
    if row.status == 'cancelled':
        raise HTTPException(status_code=409, detail='Folha cancelada não pode ser paga')
    if row.status == 'paid':
        return _payroll_payload(row)
    entry = FinancialEntry(
        tenant_id=current_user.tenant_id,
        cost_center_id=row.cost_center_id,
        account_id=row.account_id,
        payroll_record_id=row.id,
        created_by_id=current_user.id,
        created_by_name=current_user.name,
        entry_type='expense',
        category='Folha de pagamento',
        description=f'Folha {row.competence} · {row.employee_name}',
        amount=row.net_amount,
        payment_method=data.payment_method,
        entry_date=data.paid_at or datetime.now(ZoneInfo('UTC')).replace(tzinfo=None),
        status='completed',
        notes=row.notes,
        service_type=row.service_type,
        service_unit_id=row.service_unit_id,
    )
    db.add(entry)
    await db.flush()
    row.status = 'paid'
    row.paid_at = data.paid_at or datetime.now(ZoneInfo('UTC')).replace(tzinfo=None)
    row.financial_entry_id = entry.id
    await db.commit()
    await db.refresh(row)
    return _payroll_payload(row)


# ============================================================================
# SANGRIA DE CAIXA (CASH BLEED)
# ============================================================================

@router.post("/cash-session/bleed", status_code=201)
async def create_cash_bleed(
    data: CashBleedRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Record a cash bleed / withdrawal, detailing the operator and reason."""
    await _ensure_parking_staff(db, current_user)
    _require_operator_permission(current_user, 'cash.manage')

    session = await db.scalar(select(PartnerCashSession).where(
        PartnerCashSession.operator_id == current_user.id,
        PartnerCashSession.status == "open",
    ).order_by(PartnerCashSession.opened_at.desc()))

    bleed = PartnerCashBleed(
        tenant_id=current_user.tenant_id,
        parking_id=data.parking_id,
        cash_session_id=session.id if session else None,
        operator_id=current_user.id,
        operator_name=current_user.name,
        target_type=data.target_type,
        amount=round(data.amount, 2),
        reason=data.reason.strip(),
        notes=data.notes.strip() if data.notes else None,
    )
    db.add(bleed)
    await db.commit()
    await db.refresh(bleed)

    return {
        "id": bleed.id,
        "parking_id": bleed.parking_id,
        "cash_session_id": bleed.cash_session_id,
        "operator_id": bleed.operator_id,
        "operator_name": bleed.operator_name,
        "target_type": bleed.target_type,
        "amount": bleed.amount,
        "reason": bleed.reason,
        "notes": bleed.notes,
        "created_at": bleed.created_at.isoformat(),
        "receipt": {
            "title": "COMPROVANTE DE SANGRIA DE CAIXA",
            "is_fiscal": False,
            "operator": bleed.operator_name,
            "reason": bleed.reason,
            "amount": bleed.amount,
            "target": bleed.target_type,
            "timestamp": bleed.created_at.isoformat(),
        },
    }


@router.get("/cash-session/bleeds")
async def list_cash_bleeds(
    parking_id: str | None = None,
    limit: int = 50,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_parking_staff(db, current_user)
    query = select(PartnerCashBleed).where(PartnerCashBleed.tenant_id == current_user.tenant_id)
    if parking_id:
        query = query.where(PartnerCashBleed.parking_id == parking_id)
    bleeds = (await db.scalars(query.order_by(PartnerCashBleed.created_at.desc()).limit(limit))).all()

    return [
        {
            "id": b.id,
            "parking_id": b.parking_id,
            "operator_id": b.operator_id,
            "operator_name": b.operator_name,
            "target_type": b.target_type,
            "amount": b.amount,
            "reason": b.reason,
            "notes": b.notes,
            "created_at": b.created_at.isoformat(),
        }
        for b in bleeds
    ]


# ============================================================================
# ATIVAÇÃO DIRETA DE FUNCIONALIDADE (TRIAL 30 DIAS & SPLIT DE TAXAS)
# ============================================================================

@router.post("/features/{feature_key}/activate")
async def activate_partner_feature(
    feature_key: str,
    data: FeatureActivationRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Direct feature activation: 30-day free trial or automatic split deduction."""
    _ensure_parking_manager(current_user)

    profile = await db.scalar(select(PartnerProfile).where(PartnerProfile.tenant_id == current_user.tenant_id))
    feature = feature_by_key(profile.service_type if profile else None, feature_key)
    if feature is None:
        raise HTTPException(status_code=404, detail="Funcionalidade não encontrada")

    entitlement = await db.scalar(select(PartnerFeatureEntitlement).where(
        PartnerFeatureEntitlement.tenant_id == current_user.tenant_id,
        PartnerFeatureEntitlement.feature_key == feature_key,
    ))
    if entitlement is None:
        entitlement = PartnerFeatureEntitlement(
            tenant_id=current_user.tenant_id,
            feature_key=feature_key,
            is_enabled=False,
            is_paid=True,
            price=float(feature.get('price', 0) or 0),
            billing_period=data.billing_period,
        )
        db.add(entitlement)

    now = datetime.utcnow()
    price = float(entitlement.price or feature.get('price', 0) or 0)

    if data.modality == "trial":
        entitlement.is_enabled = True
        entitlement.is_trial = True
        entitlement.trial_ends_at = now + timedelta(days=30)
        entitlement.billing_modality = "trial"
        message = "Período de teste gratuito ativado por 30 dias!"
    elif data.modality == "direct_debit":
        entitlement.is_enabled = True
        entitlement.is_trial = False
        entitlement.billing_modality = "direct_debit"
        entitlement.accumulated_debt = price
        message = "Funcionalidade ativada com cobrança automática via débito no split de taxas das reservas."
    else:
        entitlement.is_enabled = True
        entitlement.is_trial = False
        entitlement.billing_modality = data.modality
        message = f"Funcionalidade ativada via pagamento ({data.modality.upper()})."

    await db.commit()
    await db.refresh(entitlement)

    return {
        "success": True,
        "feature_key": feature_key,
        "is_enabled": entitlement.is_enabled,
        "is_trial": entitlement.is_trial,
        "trial_ends_at": entitlement.trial_ends_at.isoformat() if entitlement.trial_ends_at else None,
        "billing_modality": entitlement.billing_modality,
        "accumulated_debt": entitlement.accumulated_debt,
        "requires_restart": True,
        "message": message,
    }


@router.get("/permission-profiles")
async def list_permission_profiles(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_parking_manager(current_user)
    await _ensure_partner_feature(db, current_user, 'team_management')
    rows = (await db.scalars(select(PartnerPermissionProfile).where(
        PartnerPermissionProfile.tenant_id == current_user.tenant_id,
        PartnerPermissionProfile.scope == 'partner',
        PartnerPermissionProfile.is_active.is_(True),
    ).order_by(PartnerPermissionProfile.name))).all()
    builtins = [{
        'id': None, 'name': 'Operador',
        'permissions': DEFAULT_OPERATOR_PERMISSIONS,
        'is_active': True,
    }, {
        'id': None, 'name': 'Gestor',
        'permissions': OWNER_PERMISSIONS,
        'is_active': True,
    }]
    return builtins + [_permission_profile_payload(row) for row in rows]


@router.post("/permission-profiles", status_code=201)
async def create_permission_profile(
    data: PermissionProfileRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_parking_manager(current_user)
    await _ensure_partner_feature(db, current_user, 'team_management')
    invalid = [item for item in data.permissions if item not in OPERATOR_PERMISSION_LABELS]
    if invalid:
        raise HTTPException(status_code=422, detail=f"Permissões inválidas: {', '.join(invalid)}")
    profile = PartnerPermissionProfile(
        tenant_id=current_user.tenant_id,
        scope='partner',
        name=data.name.strip(),
        permissions=json.dumps(sorted(set(data.permissions))),
    )
    db.add(profile)
    try:
        await db.commit()
    except Exception:
        await db.rollback()
        raise HTTPException(status_code=409, detail="Já existe um perfil com este nome")
    await db.refresh(profile)
    _partner_audit(db, current_user, 'permission_profile.created', 'permission_profile', profile.id, None, _permission_profile_payload(profile))
    await db.commit()
    return _permission_profile_payload(profile)


@router.put("/permission-profiles/{profile_id}")
async def update_permission_profile(
    profile_id: str,
    data: PermissionProfileRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_parking_manager(current_user)
    await _ensure_partner_feature(db, current_user, 'team_management')
    profile = await db.scalar(select(PartnerPermissionProfile).where(
        PartnerPermissionProfile.id == profile_id,
        PartnerPermissionProfile.tenant_id == current_user.tenant_id,
        PartnerPermissionProfile.scope == 'partner',
    ))
    if profile is None:
        raise HTTPException(status_code=404, detail='Perfil não encontrado')
    invalid = [item for item in data.permissions if item not in OPERATOR_PERMISSION_LABELS]
    if invalid:
        raise HTTPException(status_code=422, detail=f"Permissões inválidas: {', '.join(invalid)}")
    before = _permission_profile_payload(profile)
    profile.name = data.name.strip()
    profile.permissions = json.dumps(sorted(set(data.permissions)))
    for user in (await db.scalars(select(User).where(User.permission_profile_id == profile.id))).all():
        user.permissions = profile.permissions
    _partner_audit(db, current_user, 'permission_profile.updated', 'permission_profile', profile.id, before, _permission_profile_payload(profile))
    await db.commit()
    await db.refresh(profile)
    return {'before': before, 'after': _permission_profile_payload(profile)}


@router.delete("/permission-profiles/{profile_id}")
async def delete_permission_profile(
    profile_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_parking_manager(current_user)
    profile = await db.scalar(select(PartnerPermissionProfile).where(
        PartnerPermissionProfile.id == profile_id,
        PartnerPermissionProfile.tenant_id == current_user.tenant_id,
        PartnerPermissionProfile.scope == 'partner',
    ))
    if profile is None:
        raise HTTPException(status_code=404, detail='Perfil não encontrado')
    before = _permission_profile_payload(profile)
    profile.is_active = False
    profile.deleted_at = datetime.utcnow()
    for user in (await db.scalars(select(User).where(User.permission_profile_id == profile.id))).all():
        user.permission_profile_id = None
        user.permissions = json.dumps(DEFAULT_OPERATOR_PERMISSIONS)
    _partner_audit(db, current_user, 'permission_profile.deleted', 'permission_profile', profile.id, before, None)
    await db.commit()
    return {'deleted': True, 'before': before}


@router.put("/operators/{operator_id}/permission-profile")
async def assign_operator_permission_profile(
    operator_id: str,
    data: OperatorPermissionProfileRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_parking_manager(current_user)
    await _ensure_partner_feature(db, current_user, 'team_management')
    operator = await db.scalar(select(User).where(
        User.id == operator_id, User.tenant_id == current_user.tenant_id,
        User.role == UserRoleEnum.OPERATOR, User.deleted_at.is_(None),
    ))
    if operator is None:
        raise HTTPException(status_code=404, detail="Operador não encontrado")
    permissions = data.permissions
    profile_id = data.profile_id
    if profile_id:
        profile = await db.scalar(select(PartnerPermissionProfile).where(
            PartnerPermissionProfile.id == profile_id,
            PartnerPermissionProfile.tenant_id == current_user.tenant_id,
            PartnerPermissionProfile.scope == 'partner',
            PartnerPermissionProfile.is_active.is_(True),
        ))
        if profile is None:
            raise HTTPException(status_code=404, detail="Perfil de permissões não encontrado")
        permissions = json.loads(profile.permissions or "[]")
        operator.permission_profile_id = profile.id
    else:
        operator.permission_profile_id = None
    if permissions is None:
        raise HTTPException(status_code=422, detail="Informe um perfil ou permissões")
    invalid = [item for item in permissions if item not in OPERATOR_PERMISSION_LABELS]
    if invalid:
        raise HTTPException(status_code=422, detail=f"Permissões inválidas: {', '.join(invalid)}")
    operator.permissions = json.dumps(sorted(set(permissions)))
    _partner_audit(db, current_user, 'operator.permission_profile.assigned', 'user', operator.id, None, {
        'profile_id': operator.permission_profile_id, 'permissions': sorted(set(permissions)),
    })
    await db.commit()
    return _operator_response(operator)


@router.get("/operators", response_model=list[PartnerOperatorResponse])
async def list_partner_operators(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_any_partner_staff(db, current_user)
    result = await db.execute(
        select(User)
        .where(User.tenant_id == current_user.tenant_id)
        .where(User.role == UserRoleEnum.OPERATOR)
        .where(User.deleted_at.is_(None))
        .order_by(User.created_at.desc())
    )
    return [_operator_response(user) for user in result.scalars().all()]


@router.get("/managers", response_model=list[PartnerOperatorResponse])
async def list_partner_managers(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_partner_manager(db, current_user)
    result = await db.execute(select(User).where(
        User.tenant_id == current_user.tenant_id,
        User.role == UserRoleEnum.PARTNER_MANAGER,
        User.deleted_at.is_(None),
    ).order_by(User.created_at.desc()))
    return [_operator_response(user) for user in result.scalars().all()]


@router.post("/operators", response_model=PartnerOperatorResponse, status_code=201)
async def create_partner_operator(
    data: PartnerOperatorCreateRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    # A team belongs to the partner tenant, not to the parking module. This
    # keeps the same 1 gestor + 2 operadores rule for parking, rental and guide
    # services, including tenants that have no parking unit.
    await _ensure_partner_manager(db, current_user)
    await _ensure_partner_feature(db, current_user, 'team_management')

    if not data.accepted_terms:
        raise HTTPException(status_code=422, detail="Terms acceptance is required")

    if not data.name.strip():
        raise HTTPException(status_code=422, detail="Name is required")

    if not data.email.strip():
        raise HTTPException(status_code=422, detail="Email is required")

    if not _is_valid_email(data.email):
        raise HTTPException(status_code=422, detail="Invalid email format")

    if data.phone and not _is_valid_phone(data.phone):
        raise HTTPException(status_code=422, detail="Invalid phone format")

    if not _is_valid_password(data.password):
        raise HTTPException(
            status_code=422,
            detail="Password must have at least 8 characters, uppercase, lowercase and special character",
        )

    normalized_email = data.email.strip().lower()
    normalized_phone = re.sub(r"\D", "", data.phone or "") or None
    if normalized_phone and normalized_phone.startswith("55") and len(normalized_phone) in {12, 13}:
        normalized_phone = normalized_phone[2:]
    existing_result = await db.execute(select(User).where(User.email == normalized_email))
    if existing_result.scalar_one_or_none():
        raise HTTPException(status_code=409, detail="Email already registered")
    if normalized_phone and await db.scalar(select(User.id).where(User.phone == normalized_phone)):
        raise HTTPException(status_code=409, detail="Telefone já cadastrado")
    if data.cpf and await db.scalar(select(User.id).where(User.cpf == data.cpf)):
        raise HTTPException(status_code=409, detail="CPF já cadastrado")

    count_result = await db.execute(
        select(func.count(User.id))
        .where(User.tenant_id == current_user.tenant_id)
        .where(User.role == UserRoleEnum.OPERATOR)
        .where(User.deleted_at.is_(None))
    )
    operator_count = count_result.scalar_one()
    parking_count = await db.scalar(select(func.count(Parking.id)).where(Parking.tenant_id == current_user.tenant_id, Parking.is_active.is_(True)))
    approved_extra = await db.scalar(select(func.coalesce(func.sum(OperatorPackageRequest.quantity), 0)).where(
        OperatorPackageRequest.tenant_id == current_user.tenant_id,
        OperatorPackageRequest.status == "approved",
    )) or 0
    tenant = await db.get(Tenant, current_user.tenant_id)
    active_service_count = await db.scalar(select(func.count(ParkingService.id)).join(
        Parking, Parking.id == ParkingService.parking_id
    ).where(
        Parking.tenant_id == current_user.tenant_id,
        Parking.is_active.is_(True),
        ParkingService.is_active.is_(True),
    )) or 0
    rental_service_count = await db.scalar(select(func.count(RentalCompany.id)).where(
        RentalCompany.tenant_id == current_user.tenant_id,
        RentalCompany.is_active.is_(True),
    )) or 0
    units_with_services = await db.scalar(select(func.count(func.distinct(Parking.id))).join(
        ParkingService, ParkingService.parking_id == Parking.id
    ).where(
        Parking.tenant_id == current_user.tenant_id,
        Parking.is_active.is_(True),
        ParkingService.is_active.is_(True),
    )) or 0
    partner_profile = await db.scalar(select(PartnerProfile).where(
        PartnerProfile.tenant_id == current_user.tenant_id,
    ))
    guide_service_slots = 1 if partner_profile and partner_profile.service_type == 'tour_guide' else 0
    operator_slots = int(parking_count or 0) + int(rental_service_count) + guide_service_slots
    base_limit = (
        tenant.operator_limit_override if tenant and tenant.operator_limit_override is not None
        else max(FREE_OPERATOR_LIMIT, operator_slots * FREE_OPERATOR_LIMIT)
    )
    operator_limit = int(base_limit) + int(approved_extra)
    if operator_count >= operator_limit:
        raise HTTPException(
            status_code=402,
            detail=f"Limite de operadores atingido ({operator_limit}). Solicite operadores adicionais no painel de equipe.",
        )

    permissions = data.permissions or DEFAULT_OPERATOR_PERMISSIONS
    invalid_permissions = [
        permission
        for permission in permissions
        if permission not in OPERATOR_PERMISSION_LABELS
    ]
    if invalid_permissions:
        raise HTTPException(
            status_code=422,
            detail=f"Invalid permissions: {', '.join(invalid_permissions)}",
        )

    operator = User(
        tenant_id=current_user.tenant_id,
        name=data.name.strip(),
        firt_name=data.name.strip().split(" ")[0],
        email=normalized_email,
        password_hash=hash_password(data.password),
        phone=normalized_phone,
        cpf=data.cpf,
        phone_verified=False,
        email_verified=True,
        role=UserRoleEnum.OPERATOR,
        permissions=json.dumps(permissions),
        requires_shift=data.requires_shift,
        is_active=False,
        commission_type=data.commission_type,
        commission_value=data.commission_value,
        commission_percentage=(data.commission_value if data.commission_type == "percentage" else None),
        salary_amount=data.salary_amount,
    )
    db.add(operator)
    await db.commit()
    await db.refresh(operator)
    return _operator_response(operator)


@router.post("/managers", response_model=PartnerOperatorResponse, status_code=201)
async def create_partner_manager(
    data: PartnerManagerCreateRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Create an additional partner manager, disabled until explicitly activated."""
    await _ensure_partner_manager(db, current_user)
    if not data.accepted_terms:
        raise HTTPException(status_code=422, detail="Terms acceptance is required")
    if not data.name.strip() or not _is_valid_email(data.email):
        raise HTTPException(status_code=422, detail="Nome e e-mail válidos são obrigatórios")
    if not _is_valid_password(data.password):
        raise HTTPException(status_code=422, detail="Senha inválida")
    manager_count = await db.scalar(select(func.count(User.id)).where(
        User.tenant_id == current_user.tenant_id,
        User.role == UserRoleEnum.PARTNER_MANAGER,
        User.deleted_at.is_(None),
    )) or 0
    if int(manager_count) >= 4:
        raise HTTPException(status_code=402, detail="Limite de 4 gestores por parceiro atingido")
    email = data.email.strip().lower()
    phone = re.sub(r"\D", "", data.phone or "") or None
    if phone and phone.startswith("55") and len(phone) in {12, 13}:
        phone = phone[2:]
    if await db.scalar(select(User.id).where(User.email == email)):
        raise HTTPException(status_code=409, detail="Email já cadastrado")
    if phone and await db.scalar(select(User.id).where(User.phone == phone)):
        raise HTTPException(status_code=409, detail="Telefone já cadastrado")
    if data.cpf and await db.scalar(select(User.id).where(User.cpf == data.cpf)):
        raise HTTPException(status_code=409, detail="CPF já cadastrado")
    manager = User(
        tenant_id=current_user.tenant_id,
        name=data.name.strip(),
        firt_name=data.name.strip().split(" ")[0],
        email=email,
        password_hash=hash_password(data.password),
        phone=phone,
        cpf=data.cpf,
        role=UserRoleEnum.PARTNER_MANAGER,
        is_active=False,
        email_verified=False,
        phone_verified=False,
        requires_shift=False,
    )
    db.add(manager)
    await db.commit()
    await db.refresh(manager)
    return _operator_response(manager)


@router.put("/users/{user_id}/activation", response_model=PartnerOperatorResponse)
async def set_partner_user_activation(
    user_id: str,
    data: UserActivationRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Only a partner manager can activate/deactivate tenant users."""
    await _ensure_partner_manager(db, current_user)
    user = await db.scalar(select(User).where(
        User.id == user_id,
        User.tenant_id == current_user.tenant_id,
        User.role.in_([UserRoleEnum.OPERATOR, UserRoleEnum.PARTNER_MANAGER]),
        User.deleted_at.is_(None),
    ))
    if user is None:
        raise HTTPException(status_code=404, detail="Usuário do parceiro não encontrado")
    if user.id == current_user.id:
        raise HTTPException(status_code=422, detail="O gestor atual não pode ser desativado")
    user.is_active = data.is_active
    await db.commit()
    await db.refresh(user)
    return _operator_response(user)


def _operator_package_payload(item: OperatorPackageRequest) -> dict:
    return {
        "id": item.id,
        "quantity": item.quantity,
        "package_type": item.package_type,
        "amount": item.amount,
        "status": item.status,
        "receipt_path": bool(item.receipt_path),
        "created_at": item.created_at.isoformat() + "Z",
    }


@router.post("/operator-packages/requests", status_code=201)
async def request_operator_package(
    data: OperatorPackageRequestCreate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_parking_partner(db, current_user)
    await _ensure_partner_feature(db, current_user, 'team_management')
    if data.quantity < 1 or data.quantity > 100:
        raise HTTPException(status_code=422, detail="A quantidade deve estar entre 1 e 100 operadores.")
    if data.package_type not in {"individual", "package"}:
        raise HTTPException(status_code=422, detail="Tipo de contratação inválido.")
    item = OperatorPackageRequest(
        tenant_id=current_user.tenant_id,
        requested_by=current_user.id,
        quantity=data.quantity,
        package_type=data.package_type,
        amount=max(0, data.amount),
        status="pending_payment",
    )
    db.add(item)
    await db.commit()
    await db.refresh(item)
    return _operator_package_payload(item)


@router.get("/operator-packages/requests")
async def list_operator_package_requests(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_parking_partner(db, current_user)
    rows = (await db.scalars(select(OperatorPackageRequest).where(
        OperatorPackageRequest.tenant_id == current_user.tenant_id
    ).order_by(OperatorPackageRequest.created_at.desc()))).all()
    return [_operator_package_payload(row) for row in rows]


@router.post("/operator-packages/requests/{request_id}/receipt")
async def upload_operator_package_receipt(
    request_id: str,
    file: UploadFile = File(...),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_parking_partner(db, current_user)
    await _ensure_partner_feature(db, current_user, 'team_management')
    item = await db.scalar(select(OperatorPackageRequest).where(
        OperatorPackageRequest.id == request_id,
        OperatorPackageRequest.tenant_id == current_user.tenant_id,
    ))
    if item is None:
        raise HTTPException(status_code=404, detail="Solicitação não encontrada.")
    if file.content_type not in {"application/pdf", "image/jpeg", "image/png"}:
        raise HTTPException(status_code=422, detail="Anexe um comprovante em PDF, JPG ou PNG.")
    content = await file.read()
    if len(content) > 30 * 1024 * 1024:
        raise HTTPException(status_code=413, detail="O comprovante deve ter no máximo 30 MB.")
    target_dir = Path("/app/storage/operator_packages") / current_user.tenant_id
    target_dir.mkdir(parents=True, exist_ok=True)
    target = target_dir / f"{item.id}_{Path(file.filename or 'receipt').name}"
    target.write_bytes(content)
    item.receipt_path = str(target)
    item.status = "pending_review"
    await db.commit()
    return _operator_package_payload(item)

@router.put("/operators/{operator_id}/shift-requirement")
async def set_operator_shift_requirement(
    operator_id: str,
    data: OperatorShiftRequirementRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_partner_manager(db, current_user)
    await _ensure_partner_feature(db, current_user, "team_management")
    operator = await db.scalar(select(User).where(
        User.id == operator_id,
        User.tenant_id == current_user.tenant_id,
        User.role == UserRoleEnum.OPERATOR,
    ))
    if operator is None:
        raise HTTPException(status_code=404, detail="Operador não encontrado")
    operator.requires_shift = data.requires_shift
    await db.commit()
    return {"operator_id": operator.id, "requires_shift": operator.requires_shift}


@router.put("/operators/{operator_id}/compensation", response_model=PartnerOperatorResponse)
async def set_operator_compensation(
    operator_id: str,
    data: OperatorCompensationRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Gestor-only salary and commission configuration for payroll."""
    await _ensure_partner_manager(db, current_user)
    await _ensure_partner_feature(db, current_user, "team_management")
    if data.commission_type == "percentage" and data.commission_value > 100:
        raise HTTPException(status_code=422, detail="A comissão percentual não pode exceder 100%")
    operator = await db.scalar(select(User).where(
        User.id == operator_id,
        User.tenant_id == current_user.tenant_id,
        User.role == UserRoleEnum.OPERATOR,
        User.deleted_at.is_(None),
    ).with_for_update())
    if operator is None:
        raise HTTPException(status_code=404, detail="Operador não encontrado")
    operator.commission_type = data.commission_type
    operator.commission_value = data.commission_value
    operator.commission_percentage = data.commission_value if data.commission_type == "percentage" else None
    operator.salary_amount = data.salary_amount
    await db.commit()
    await db.refresh(operator)
    return _operator_response(operator)


@router.get("/operators/{operator_id}/parkings")
async def operator_parkings(operator_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    await _ensure_partner_manager(db, current_user)
    await _ensure_partner_feature(db, current_user, 'team_management')
    operator = await db.scalar(select(User).where(User.id == operator_id, User.tenant_id == current_user.tenant_id, User.role == UserRoleEnum.OPERATOR))
    if operator is None: raise HTTPException(status_code=404, detail="Operador não encontrado")
    rows = (await db.scalars(select(OperatorParkingAssignment).where(OperatorParkingAssignment.operator_id == operator_id))).all()
    return [row.parking_id for row in rows]

@router.put("/operators/{operator_id}/parkings")
async def assign_operator_parkings(operator_id: str, data: OperatorParkingAssignmentRequest, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    await _ensure_partner_manager(db, current_user)
    await _ensure_partner_feature(db, current_user, 'team_management')
    operator = await db.scalar(select(User).where(User.id == operator_id, User.tenant_id == current_user.tenant_id, User.role == UserRoleEnum.OPERATOR))
    if operator is None: raise HTTPException(status_code=404, detail="Operador não encontrado")
    requested_ids = list(dict.fromkeys(data.parking_ids))
    valid = (await db.scalars(select(Parking.id).where(Parking.tenant_id == current_user.tenant_id, Parking.id.in_(requested_ids)))).all() if requested_ids else []
    if set(valid) != set(requested_ids):
        raise HTTPException(status_code=422, detail="Uma ou mais unidades não pertencem a esta empresa.")
    await db.execute(delete(OperatorParkingAssignment).where(OperatorParkingAssignment.operator_id == operator_id))
    db.add_all([OperatorParkingAssignment(operator_id=operator_id, parking_id=parking_id) for parking_id in valid])
    await db.commit()
    saved = (await db.scalars(select(OperatorParkingAssignment.parking_id).where(OperatorParkingAssignment.operator_id == operator_id))).all()
    return {"operator_id": operator_id, "parking_ids": saved}


@router.get("/operators/{operator_id}/service-units")
async def operator_service_units(
    operator_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_partner_manager(db, current_user)
    await _ensure_partner_feature(db, current_user, "team_management")
    operator = await db.scalar(select(User).where(
        User.id == operator_id,
        User.tenant_id == current_user.tenant_id,
        User.role == UserRoleEnum.OPERATOR,
    ))
    if operator is None:
        raise HTTPException(status_code=404, detail="Operador não encontrado")
    rows = (await db.scalars(select(OperatorServiceAssignment).where(
        OperatorServiceAssignment.operator_id == operator_id,
        OperatorServiceAssignment.deleted_at.is_(None),
    ))).all()
    result = [{"service_type": row.service_type, "service_unit_id": row.service_unit_id} for row in rows]
    legacy_ids = (await db.scalars(select(OperatorParkingAssignment.parking_id).where(
        OperatorParkingAssignment.operator_id == operator_id,
    ))).all()
    known = {(item["service_type"], item["service_unit_id"]) for item in result}
    result.extend(
        {"service_type": "parking", "service_unit_id": parking_id}
        for parking_id in legacy_ids
        if ("parking", parking_id) not in known
    )
    return result


@router.put("/operators/{operator_id}/service-units")
async def assign_operator_service_units(
    operator_id: str,
    data: OperatorServiceAssignmentRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_partner_manager(db, current_user)
    await _ensure_partner_feature(db, current_user, "team_management")
    operator = await db.scalar(select(User).where(
        User.id == operator_id,
        User.tenant_id == current_user.tenant_id,
        User.role == UserRoleEnum.OPERATOR,
    ))
    if operator is None:
        raise HTTPException(status_code=404, detail="Operador não encontrado")
    requested = list({(item.service_type, item.service_unit_id) for item in data.service_units})
    for service_type, unit_id in requested:
        valid = False
        if service_type in {"parking", "sports_field"}:
            valid = await db.scalar(select(Parking.id).where(Parking.id == unit_id, Parking.tenant_id == current_user.tenant_id)) is not None
        elif service_type == "vehicle_rental":
            valid = await db.scalar(select(RentalCompany.id).where(RentalCompany.id == unit_id, RentalCompany.tenant_id == current_user.tenant_id)) is not None
        elif service_type in {"tourism_company", "tour_guide"}:
            valid = await db.scalar(select(TourismUnit.id).where(TourismUnit.id == unit_id, TourismUnit.tenant_id == current_user.tenant_id)) is not None
        if not valid:
            raise HTTPException(status_code=422, detail="Uma ou mais unidades não pertencem a esta empresa.")
    await db.execute(delete(OperatorServiceAssignment).where(OperatorServiceAssignment.operator_id == operator_id))
    # Keep the parking table synchronized because existing shift/map queries
    # still read this legacy relation.
    await db.execute(delete(OperatorParkingAssignment).where(OperatorParkingAssignment.operator_id == operator_id))
    db.add_all([
        OperatorServiceAssignment(operator_id=operator_id, service_type=service_type, service_unit_id=unit_id)
        for service_type, unit_id in requested
    ])
    db.add_all([
        OperatorParkingAssignment(operator_id=operator_id, parking_id=unit_id)
        for service_type, unit_id in requested
        if service_type in {"parking", "sports_field"}
    ])
    await db.commit()
    return {"operator_id": operator_id, "service_units": [
        {"service_type": service_type, "service_unit_id": unit_id}
        for service_type, unit_id in requested
    ]}

@router.get("/cash-session")
async def current_cash_session(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    if current_user.role != UserRoleEnum.OPERATOR:
        raise HTTPException(status_code=403, detail="Somente operadores possuem caixa de turno")
    session = await db.scalar(select(PartnerCashSession).where(
        PartnerCashSession.operator_id == current_user.id,
        PartnerCashSession.status == "open",
    ).order_by(PartnerCashSession.opened_at.desc()))
    if session is None:
        return {"open": False}
    return _cash_session_payload(session)


@router.post("/cash-session", status_code=201)
async def open_cash_session(
    data: CashSessionOpenRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    if current_user.role != UserRoleEnum.OPERATOR:
        raise HTTPException(status_code=403, detail="Somente operadores podem abrir o caixa")
    parking = await db.scalar(select(Parking).where(
        Parking.id == data.parking_id, Parking.tenant_id == current_user.tenant_id,
    ))
    if parking is None:
        raise HTTPException(status_code=404, detail="Estacionamento não encontrado")
    await _ensure_operator_on_parking_shift(db, current_user.id, parking.id)
    _require_operator_permission(current_user, 'cash.manage')
    existing = await db.scalar(select(PartnerCashSession).where(
        PartnerCashSession.operator_id == current_user.id,
        PartnerCashSession.status == "open",
    ).with_for_update())
    if existing:
        raise HTTPException(status_code=409, detail="Já existe um caixa aberto para este operador")

    now_local = _now_schedule_local()
    # Assegura que há um turno ativo registrado para o operador
    active_shift = await db.scalar(select(OperatorWorkShift).where(
        OperatorWorkShift.operator_id == current_user.id,
        OperatorWorkShift.parking_id == parking.id,
        OperatorWorkShift.starts_at <= now_local,
        OperatorWorkShift.ends_at >= now_local,
    ).limit(1))
    if active_shift is None:
        db.add(OperatorWorkShift(
            operator_id=current_user.id,
            parking_id=parking.id,
            starts_at=now_local,
            ends_at=now_local + timedelta(hours=8),
        ))

    session = PartnerCashSession(
        operator_id=current_user.id, parking_id=parking.id,
        opened_at=datetime.utcnow(), status="open",
        parking_opening_cash=data.parking_opening_cash,
        convenience_opening_cash=data.convenience_opening_cash,
    )
    db.add(session)
    await db.commit()
    await db.refresh(session)
    return _cash_session_payload(session)


@router.post("/cash-session/close")
async def close_cash_session(
    data: CashSessionCloseRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    if current_user.role != UserRoleEnum.OPERATOR:
        raise HTTPException(status_code=403, detail="Somente operadores podem fechar o caixa")
    session = await db.scalar(select(PartnerCashSession).where(
        PartnerCashSession.operator_id == current_user.id,
        PartnerCashSession.status == "open",
    ).with_for_update())
    if session is None:
        raise HTTPException(status_code=409, detail="Não existe caixa aberto para este operador")
    session.status = "closed"
    session.closed_at = datetime.utcnow()
    session.parking_closing_cash = data.parking_closing_cash
    session.convenience_closing_cash = data.convenience_closing_cash
    session.closing_notes = data.closing_notes
    await db.commit()
    await db.refresh(session)
    return _cash_session_payload(session)


def _cash_session_payload(session: PartnerCashSession) -> dict:
    return {
        "id": session.id, "operator_id": session.operator_id,
        "parking_id": session.parking_id, "status": session.status,
        "opened_at": session.opened_at.isoformat(),
        "closed_at": session.closed_at.isoformat() if session.closed_at else None,
        "parking_opening_cash": session.parking_opening_cash,
        "convenience_opening_cash": session.convenience_opening_cash,
        "parking_closing_cash": session.parking_closing_cash,
        "convenience_closing_cash": session.convenience_closing_cash,
        "closing_notes": session.closing_notes,
    }


@router.get("/shifts")
async def list_operator_shifts(db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    # A closed shift must still be visible so the operator can consult the
    # schedule and open the next cash session. Operational endpoints enforce
    # the cash-session requirement separately.
    await _ensure_shift_partner(db, current_user, require_manager=False)
    if current_user.role != UserRoleEnum.OPERATOR:
        await _ensure_partner_feature(db, current_user, 'team_management')
    query = (
        select(OperatorWorkShift)
        .outerjoin(User, User.id == OperatorWorkShift.operator_id)
        .outerjoin(Parking, Parking.id == OperatorWorkShift.parking_id)
        .outerjoin(RentalCompany, RentalCompany.id == OperatorWorkShift.rental_company_id)
        .outerjoin(TourismUnit, TourismUnit.id == OperatorWorkShift.tourism_unit_id)
        .where(
            or_(Parking.tenant_id == current_user.tenant_id,
                RentalCompany.tenant_id == current_user.tenant_id,
                TourismUnit.tenant_id == current_user.tenant_id),
            or_(OperatorWorkShift.operator_id.is_(None), User.deleted_at.is_(None)),
        )
    )
    if current_user.role == UserRoleEnum.OPERATOR:
        query = query.where(OperatorWorkShift.operator_id == current_user.id)
    rows = (await db.scalars(query.order_by(OperatorWorkShift.starts_at.desc()))).all()
    return [{"id": r.id, "operator_id": r.operator_id, "parking_id": r.parking_id,
             "rental_company_id": r.rental_company_id, "service_type": r.service_type,
             "tourism_unit_id": r.tourism_unit_id,
             "starts_at": r.starts_at.isoformat(), "ends_at": r.ends_at.isoformat()} for r in rows]

@router.post("/shifts", status_code=201)
async def create_operator_shift(data: OperatorShiftRequest, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    await _ensure_shift_partner(db, current_user)
    await _ensure_partner_feature(db, current_user, 'team_management')
    starts_at = _schedule_local(data.starts_at)
    ends_at = _schedule_local(data.ends_at)
    if ends_at <= starts_at: raise HTTPException(status_code=422, detail="Fim do turno deve ser posterior ao início")
    operator = await db.scalar(select(User).where(User.id == data.operator_id, User.tenant_id == current_user.tenant_id, User.role == UserRoleEnum.OPERATOR).with_for_update())
    parking = None
    rental_company = None
    tourism_unit = None
    assigned = None
    if data.service_type == 'vehicle_rental':
        rental_company = await db.scalar(select(RentalCompany).where(
            RentalCompany.id == data.rental_company_id,
            RentalCompany.tenant_id == current_user.tenant_id,
            RentalCompany.is_active.is_(True),
        ))
        if rental_company is None:
            raise HTTPException(status_code=422, detail="Unidade de locação inválida")
    elif data.service_type in {'tourism_company', 'tourism'}:
        tourism_unit = await db.scalar(select(TourismUnit).where(
            TourismUnit.id == data.tourism_unit_id,
            TourismUnit.tenant_id == current_user.tenant_id,
            TourismUnit.is_active.is_(True),
        ))
        if tourism_unit is None:
            raise HTTPException(status_code=422, detail="Unidade turística inválida")
    else:
        parking = await db.scalar(select(Parking).where(Parking.id == data.parking_id, Parking.tenant_id == current_user.tenant_id))
        assigned = await db.scalar(select(OperatorParkingAssignment).where(OperatorParkingAssignment.operator_id == data.operator_id, OperatorParkingAssignment.parking_id == data.parking_id)) if data.operator_id else None
        if not parking or (data.operator_id and (not operator or not assigned)):
            raise HTTPException(status_code=422, detail="Operador não está associado a este estacionamento")
    if data.service_type in {'vehicle_rental', 'tourism_company', 'tourism'} and data.operator_id and operator is None:
        raise HTTPException(status_code=422, detail="Operador inválido para esta unidade")
    if data.operator_id:
        await _ensure_operator_has_no_shift_conflict(db, data.operator_id, starts_at, ends_at)
    shift = OperatorWorkShift(
        operator_id=data.operator_id,
        parking_id=parking.id if parking else None,
        rental_company_id=rental_company.id if rental_company else None,
        tourism_unit_id=tourism_unit.id if tourism_unit else None,
        service_type=data.service_type,
        starts_at=starts_at,
        ends_at=ends_at,
    )
    db.add(shift); await db.commit(); await db.refresh(shift)
    return {"id": shift.id, "operator_id": shift.operator_id, "parking_id": shift.parking_id,
            "rental_company_id": shift.rental_company_id, "tourism_unit_id": shift.tourism_unit_id, "service_type": shift.service_type,
            "starts_at": shift.starts_at.isoformat(), "ends_at": shift.ends_at.isoformat()}

@router.delete("/shifts/{shift_id}", status_code=204)
async def cancel_operator_shift(shift_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    await _ensure_shift_partner(db, current_user)
    await _ensure_partner_feature(db, current_user, 'team_management')
    shift = await db.scalar(
        select(OperatorWorkShift)
        .outerjoin(Parking, Parking.id == OperatorWorkShift.parking_id)
        .outerjoin(RentalCompany, RentalCompany.id == OperatorWorkShift.rental_company_id)
        .outerjoin(TourismUnit, TourismUnit.id == OperatorWorkShift.tourism_unit_id)
        .where(OperatorWorkShift.id == shift_id, or_(Parking.tenant_id == current_user.tenant_id, RentalCompany.tenant_id == current_user.tenant_id, TourismUnit.tenant_id == current_user.tenant_id))
    )
    if shift is None: raise HTTPException(status_code=404, detail="Turno não encontrado")
    db.add(OperatorScheduleHistory(
        parking_id=shift.parking_id,
        rental_company_id=shift.rental_company_id,
        service_type=shift.service_type,
        changed_by=current_user.id,
        action="cancelled",
        details=json.dumps({"shift_id": shift_id}),
    ))
    await db.delete(shift); await db.commit()

@router.put("/shifts/{shift_id}")
async def update_operator_shift(shift_id: str, data: OperatorShiftUpdateRequest, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    """Assign or edit a shift while keeping operators conflict-free across units."""
    await _ensure_shift_partner(db, current_user)
    await _ensure_partner_feature(db, current_user, 'team_management')
    shift = await db.scalar(
        select(OperatorWorkShift)
        .outerjoin(Parking, Parking.id == OperatorWorkShift.parking_id)
        .outerjoin(RentalCompany, RentalCompany.id == OperatorWorkShift.rental_company_id)
        .outerjoin(TourismUnit, TourismUnit.id == OperatorWorkShift.tourism_unit_id)
        .where(
            OperatorWorkShift.id == shift_id,
            or_(Parking.tenant_id == current_user.tenant_id, RentalCompany.tenant_id == current_user.tenant_id, TourismUnit.tenant_id == current_user.tenant_id),
        )
    )
    if shift is None:
        raise HTTPException(status_code=404, detail="Turno não encontrado")

    starts_at = _schedule_local(data.starts_at)
    ends_at = _schedule_local(data.ends_at)
    if ends_at <= starts_at:
        raise HTTPException(status_code=422, detail="Fim do turno deve ser posterior ao início")

    if data.operator_id:
        operator = await db.scalar(select(User).where(
            User.id == data.operator_id,
            User.tenant_id == current_user.tenant_id,
            User.role == UserRoleEnum.OPERATOR,
            User.is_active.is_(True),
        ).with_for_update())
        assigned = await db.scalar(select(OperatorParkingAssignment.id).where(
            OperatorParkingAssignment.operator_id == data.operator_id,
            OperatorParkingAssignment.parking_id == shift.parking_id,
        )) if shift.service_type == "parking" else True
        if operator is None or assigned is None:
            raise HTTPException(status_code=422, detail="Operador não está ativo e autorizado para esta unidade")
        await _ensure_operator_has_no_shift_conflict(
            db, data.operator_id, starts_at, ends_at, exclude_shift_id=shift.id,
        )

    previous = {
        "operator_id": shift.operator_id,
        "starts_at": shift.starts_at.isoformat(),
        "ends_at": shift.ends_at.isoformat(),
    }
    shift.operator_id = data.operator_id
    shift.starts_at = starts_at
    shift.ends_at = ends_at
    db.add(OperatorScheduleHistory(
        parking_id=shift.parking_id,
        rental_company_id=shift.rental_company_id,
        service_type=shift.service_type,
        changed_by=current_user.id,
        action="updated",
        details=json.dumps({"shift_id": shift.id, "before": previous, "after": {
            "operator_id": shift.operator_id,
            "starts_at": starts_at.isoformat(),
            "ends_at": ends_at.isoformat(),
        }}),
    ))
    await db.commit()
    await db.refresh(shift)
    return {"id": shift.id, "operator_id": shift.operator_id, "parking_id": shift.parking_id, "starts_at": shift.starts_at.isoformat(), "ends_at": shift.ends_at.isoformat()}

@router.get("/work-profiles")
async def list_work_profiles(db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    await _ensure_shift_partner(db, current_user)
    await _ensure_partner_feature(db, current_user, 'team_management')
    rows = (await db.scalars(select(OperatorWorkProfile).join(User, User.id == OperatorWorkProfile.operator_id).where(User.tenant_id == current_user.tenant_id))).all()
    return [{"id": r.id, "operator_id": r.operator_id, "parking_id": r.parking_id, "daily_hours": r.daily_hours, "lunch_minutes": r.lunch_minutes, "days_off": r.days_off_list(), "work_modality": r.work_modality, "bank_hours": r.bank_hours} for r in rows]

@router.put("/work-profiles", status_code=200)
async def save_work_profile(data: OperatorWorkProfileRequest, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    await _ensure_parking_partner(db, current_user)
    await _ensure_partner_feature(db, current_user, 'team_management')
    if data.work_modality not in {"8h", "12h", "24h"} or not 1 <= data.daily_hours <= 24 or not 0 <= data.lunch_minutes <= 180 or data.bank_hours < 0 or any(day < 0 or day > 6 for day in data.days_off):
        raise HTTPException(status_code=422, detail="Jornada ou folgas inválidas")
    operator = await db.scalar(select(User).where(User.id == data.operator_id, User.tenant_id == current_user.tenant_id, User.role == UserRoleEnum.OPERATOR))
    assigned = await db.scalar(select(OperatorParkingAssignment).where(OperatorParkingAssignment.operator_id == data.operator_id, OperatorParkingAssignment.parking_id == data.parking_id))
    if not operator or not assigned: raise HTTPException(status_code=422, detail="Operador não está associado a este estacionamento")
    profile = await db.scalar(select(OperatorWorkProfile).where(OperatorWorkProfile.operator_id == data.operator_id, OperatorWorkProfile.parking_id == data.parking_id))
    action = "updated" if profile else "created"
    if profile is None:
        profile = OperatorWorkProfile(operator_id=data.operator_id, parking_id=data.parking_id)
        db.add(profile)
    profile.daily_hours = data.daily_hours; profile.lunch_minutes = data.lunch_minutes; profile.days_off = json.dumps(sorted(set(data.days_off))); profile.work_modality = data.work_modality; profile.bank_hours = data.bank_hours
    db.add(OperatorScheduleHistory(parking_id=data.parking_id, changed_by=current_user.id, action=action, details=json.dumps({"operator_id": data.operator_id, "daily_hours": data.daily_hours, "lunch_minutes": data.lunch_minutes, "days_off": data.days_off, "work_modality": data.work_modality, "bank_hours": data.bank_hours})))
    await db.commit(); await db.refresh(profile)
    return {"id": profile.id, "operator_id": profile.operator_id, "parking_id": profile.parking_id, "daily_hours": profile.daily_hours, "lunch_minutes": profile.lunch_minutes, "days_off": profile.days_off_list(), "work_modality": profile.work_modality, "bank_hours": profile.bank_hours}

@router.get("/schedule-history")
async def schedule_history(db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    await _ensure_parking_partner(db, current_user)
    await _ensure_partner_feature(db, current_user, 'team_management')
    rows = (await db.scalars(
        select(OperatorScheduleHistory)
        .outerjoin(Parking, Parking.id == OperatorScheduleHistory.parking_id)
        .outerjoin(RentalCompany, RentalCompany.id == OperatorScheduleHistory.rental_company_id)
        .where(or_(Parking.tenant_id == current_user.tenant_id, RentalCompany.tenant_id == current_user.tenant_id))
        .order_by(OperatorScheduleHistory.created_at.desc())
    )).all()
    return [{"id": r.id, "parking_id": r.parking_id, "rental_company_id": r.rental_company_id,
             "service_type": r.service_type, "changed_by": r.changed_by, "action": r.action,
             "details": json.loads(r.details or "{}"), "created_at": r.created_at.isoformat()} for r in rows]

@router.post("/shifts/suggest")
async def suggest_operator_shifts(data: ShiftSuggestionRequest, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    """Sugere uma escala rotativa; o gestor pode editar antes de confirmar."""
    await _ensure_parking_partner(db, current_user)
    await _ensure_partner_feature(db, current_user, 'team_management')
    if data.ends_on < data.starts_on or not 1 <= data.daily_hours <= 24:
        raise HTTPException(status_code=422, detail="Período, operadores ou carga horária inválidos")
    parking = None
    tourism_unit = None
    if data.service_type in {'tourism_company', 'tourism'}:
        tourism_unit = await db.scalar(select(TourismUnit).where(TourismUnit.id == data.tourism_unit_id, TourismUnit.tenant_id == current_user.tenant_id, TourismUnit.is_active.is_(True)))
        if tourism_unit is None: raise HTTPException(status_code=404, detail="Unidade turística não encontrada")
        assigned = (await db.scalars(select(OperatorServiceAssignment.operator_id).where(OperatorServiceAssignment.service_unit_id == data.tourism_unit_id, OperatorServiceAssignment.operator_id.in_(data.operator_ids)))).all()
    else:
        parking = await db.scalar(select(Parking).where(Parking.id == data.parking_id, Parking.tenant_id == current_user.tenant_id))
        if parking is None: raise HTTPException(status_code=404, detail="Estacionamento não encontrado")
        assigned = (await db.scalars(select(OperatorParkingAssignment.operator_id).where(OperatorParkingAssignment.parking_id == data.parking_id, OperatorParkingAssignment.operator_id.in_(data.operator_ids)))).all()
    if len(assigned) != len(set(data.operator_ids)): raise HTTPException(status_code=422, detail="Todos os operadores precisam estar associados à unidade")
    regime = data.work_regime or getattr(parking or tourism_unit, "work_regime", "commercial") or "commercial"
    if regime not in {"commercial", "three_shifts", "24h_on_3off", "administrative_8h"}:
        raise HTTPException(status_code=422, detail="Modelo de jornada inválido")
    duration = int(data.daily_hours * 60)
    configured_hours = json.loads((parking or tourism_unit).operating_hours or '{}')
    if not configured_hours and regime not in {"three_shifts", "24h_on_3off"} and not (data.opening_time and data.closing_time):
        raise HTTPException(status_code=422, detail="Configure o funcionamento da unidade ou informe abertura e fechamento para gerar esta escala.")
    weekday_keys = ('mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun')
    suggestions = []
    local_start = _schedule_local(data.starts_on)
    local_end = _schedule_local(data.ends_on)
    day = local_start.replace(hour=0, minute=0, second=0, microsecond=0)
    end_day = local_end.replace(hour=0, minute=0, second=0, microsecond=0)
    index = 0
    rotation_cursor = 0
    last_24h_shift_day: dict[str, int] = {}
    conflicts = set()
    if data.operator_ids:
        conflict_window_start = max(day, _now_schedule_local())
        existing = (await db.scalars(select(OperatorWorkShift).where(
            OperatorWorkShift.operator_id.in_(data.operator_ids),
            OperatorWorkShift.starts_at < end_day + timedelta(days=1),
            OperatorWorkShift.ends_at > conflict_window_start,
        ))).all()
        conflicts = {shift.operator_id for shift in existing}
    conflict_operator_ids = sorted(conflicts)
    while day <= end_day:
        day_hours = None if regime in {"three_shifts", "24h_on_3off"} else configured_hours.get(weekday_keys[day.weekday()])
        if regime not in {"three_shifts", "24h_on_3off"} and not configured_hours and data.opening_time and data.closing_time:
            day_hours = {"open": data.opening_time, "close": data.closing_time}
        if regime not in {"three_shifts", "24h_on_3off"} and not day_hours:
            day += timedelta(days=1)
            continue
        candidates = [operator_id for operator_id in data.operator_ids if operator_id not in conflicts]
        slots: list[tuple[datetime, datetime]] = []
        if regime == "three_shifts":
            slots = [(day + timedelta(hours=slot * 8), day + timedelta(hours=(slot + 1) * 8)) for slot in range(3)]
        elif regime == "24h_on_3off":
            slots = [(day, day + timedelta(days=1))]
        else:
            open_text = day_hours.get('open', '08:00')
            hour, minute = (int(part) for part in open_text.split(':', 1))
            start = day.replace(hour=hour, minute=minute)
            close_text = day_hours.get('close', '18:00')
            close_hour, close_minute = (int(part) for part in close_text.split(':', 1))
            closing = day.replace(hour=close_hour, minute=close_minute)
            if closing <= start:
                closing += timedelta(days=1)
            operating_minutes = int((closing - start).total_seconds() // 60)
            max_shift_minutes = 8 * 60 if regime == "administrative_8h" else duration
            slot_count = max(1, (operating_minutes + max_shift_minutes - 1) // max_shift_minutes)
            # Overlap shift starts to avoid a gap when the opening window is
            # longer than one employee's configured workday.
            for slot in range(slot_count):
                slot_start = start + timedelta(minutes=min(slot * max_shift_minutes, max(operating_minutes - 60, 0)))
                slot_end = min(slot_start + timedelta(minutes=max_shift_minutes), closing)
                slots.append((slot_start, slot_end))

        for slot_number, (slot_start, slot_end) in enumerate(slots):
            if regime == "24h_on_3off":
                operator_id = None
                if candidates:
                    for offset in range(len(candidates)):
                        candidate_index = (rotation_cursor + offset) % len(candidates)
                        candidate_id = candidates[candidate_index]
                        last_day = last_24h_shift_day.get(candidate_id, -4)
                        if index - last_day >= 4:
                            operator_id = candidate_id
                            last_24h_shift_day[candidate_id] = index
                            rotation_cursor = (candidate_index + 1) % len(candidates)
                            break
            elif regime == "three_shifts":
                operator_id = candidates[(index + slot_number) % len(candidates)] if candidates and slot_number < len(candidates) else None
            else:
                operator_id = candidates[(index + slot_number) % len(candidates)] if candidates and slot_number < len(candidates) else None
            suggestions.append({"operator_id": operator_id, "starts_at": slot_start.isoformat(), "ends_at": slot_end.isoformat(), "work_regime": regime})
        index += 1
        day += timedelta(days=1)
    required_people = 3 if regime == "three_shifts" else (4 if regime == "24h_on_3off" else 1)
    warning = None
    if regime == "three_shifts" and len(data.operator_ids) < required_people:
        warning = "Cobertura pendente: três faixas de 8h foram criadas por dia. Os turnos sem operador continuam abertos para atribuição posterior."
    elif regime == "24h_on_3off" and len(data.operator_ids) < 4:
        warning = "A jornada 24h + 3 dias de folga deixa dias descobertos com menos de quatro operadores. Os dias sem operador aparecem como turnos abertos."
    if conflict_operator_ids:
        conflict_names = (await db.scalars(select(User.name).where(User.id.in_(conflict_operator_ids)))).all()
        warning = " ".join(filter(None, [warning, "Operadores já escalados em outra unidade no período foram removidos desta sugestão: " + ", ".join(conflict_names) + "."])).strip()
    return {"parking_id": data.parking_id, "work_regime": regime, "suggestions": suggestions, "required_people": required_people, "coverage_warning": warning, "conflicting_operator_ids": conflict_operator_ids, "rule": "A escala respeita a jornada escolhida. Turnos descobertos permanecem abertos; conflitos futuros em outra unidade não são atribuídos."}


@router.get(
    "/parking-management",
    response_model=list[ParkingManagementResponse],
)
async def list_managed_parkings(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_parking_partner(db, current_user)
    await _ensure_partner_feature(db, current_user, 'parking_management')
    parkings = await ParkingManagementService.list_for_tenant(db, current_user.tenant_id)
    # Operators need the unit list to open their cash before operational
    # routes are unlocked. Keep the list read-only and restricted to their
    # assignments; map/reservation/POS endpoints still require an open cash.
    if current_user.role == UserRoleEnum.OPERATOR:
        assigned_ids = set((await db.scalars(select(OperatorParkingAssignment.parking_id).where(
            OperatorParkingAssignment.operator_id == current_user.id,
        ))).all())
        parkings = [parking for parking in parkings if parking.id in assigned_ids]
    return parkings


@router.post(
    "/parking-management",
    response_model=ParkingManagementResponse,
    status_code=201,
)
async def create_managed_parking(
    data: ParkingManagementRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_parking_partner(db, current_user)
    await _ensure_partner_feature(db, current_user, 'parking_management')
    await _ensure_unit_capacity(db, current_user.tenant_id)
    if data.services:
        await _ensure_partner_feature(db, current_user, 'services_management')
    await _ensure_service_capacity(db, current_user.tenant_id, len(data.services))
    return await ParkingManagementService.create_for_tenant(
        db, current_user.tenant_id, data,
    )


@router.get(
    "/parking-management/{parking_id}",
    response_model=ParkingManagementResponse,
)
async def get_managed_parking(
    parking_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_parking_partner(db, current_user)
    await _ensure_partner_feature(db, current_user, 'parking_management')
    return await ParkingManagementService.get_for_tenant(
        db,
        current_user.tenant_id,
        parking_id,
    )


@router.put(
    "/parking-management/{parking_id}",
    response_model=ParkingManagementResponse,
)
async def update_managed_parking(
    parking_id: str,
    data: ParkingManagementRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _ensure_parking_partner(db, current_user)
    await _ensure_partner_feature(db, current_user, 'parking_management')
    current = await db.scalar(select(Parking).where(
        Parking.id == parking_id, Parking.tenant_id == current_user.tenant_id
    ))
    if current is None:
        raise HTTPException(status_code=404, detail='Estacionamento não encontrado')
    current_service_rows = (await db.scalars(select(ParkingService).where(
        ParkingService.parking_id == parking_id
    ))).all()
    current_services = len(current_service_rows)
    old_service_data = sorted(
        (service.code, service.name, float(service.price), bool(service.is_active))
        for service in current_service_rows
    )
    new_service_data = sorted(
        (service.code, service.name, float(service.price), bool(service.is_active))
        for service in data.services
    )
    if old_service_data != new_service_data:
        await _ensure_partner_feature(db, current_user, 'services_management')
    total_services = int(await db.scalar(
        select(func.count(ParkingService.id)).join(Parking, Parking.id == ParkingService.parking_id)
        .where(Parking.tenant_id == current_user.tenant_id)
    ) or 0)
    await _ensure_service_capacity(
        db, current_user.tenant_id, max(
            0, total_services - current_services + sum(1 for service in data.services if service.is_active)
        )
    )
    return await ParkingManagementService.update_for_tenant(
        db, current_user.tenant_id, parking_id, data,
    )


async def _ensure_partner_feature(db: AsyncSession, user: User, key: str) -> dict:
    profile = await db.scalar(select(PartnerProfile).where(PartnerProfile.tenant_id == user.tenant_id))
    feature = feature_by_key(profile.service_type if profile else None, key)
    if feature is None:
        raise HTTPException(status_code=403, detail={'code': 'feature_unavailable', 'feature_key': key})
    entitlement = await db.scalar(select(PartnerFeatureEntitlement).where(
        PartnerFeatureEntitlement.tenant_id == user.tenant_id,
        PartnerFeatureEntitlement.feature_key == key,
    ))
    enabled = entitlement.is_enabled if entitlement else feature['default_is_enabled']
    if entitlement and entitlement.expires_at and entitlement.expires_at.replace(tzinfo=None) <= datetime.utcnow():
        enabled = False
    if not enabled:
        raise HTTPException(status_code=403, detail={
            'code': 'feature_locked', 'feature_key': key, 'name': feature['name'],
            'is_paid': entitlement.is_paid if entitlement else feature['default_is_paid'],
            'price': entitlement.price if entitlement else 0,
            'billing_period': entitlement.billing_period if entitlement else feature['default_billing_period'],
            'billing_prices': _feature_prices(entitlement),
        })
    return feature


async def _ensure_any_partner_feature(db: AsyncSession, user: User, keys: tuple[str, ...]):
    errors = []
    for key in keys:
        try:
            await _ensure_partner_feature(db, user, key)
            return
        except HTTPException as error:
            errors.append(error.detail)
    raise HTTPException(status_code=403, detail={'code': 'features_locked', 'features': errors})


async def _feature_request_price(
    db: AsyncSession, tenant_id: str, key: str
) -> tuple[bool, float, bool]:
    profile = await db.scalar(select(PartnerProfile).where(PartnerProfile.tenant_id == tenant_id))
    feature = feature_by_key(profile.service_type if profile else None, key)
    entitlement = await db.scalar(select(PartnerFeatureEntitlement).where(
        PartnerFeatureEntitlement.tenant_id == tenant_id, PartnerFeatureEntitlement.feature_key == key
    ))
    return (
        entitlement.is_paid,
        float(entitlement.price),
        entitlement.is_enabled,
    ) if entitlement else (
        bool(feature and feature['default_is_paid']),
        0.0,
        bool(feature and feature['default_is_enabled']),
    )


async def _ensure_service_capacity(db: AsyncSession, tenant_id: str, requested_total: int):
    approved_capacity = int(await db.scalar(select(func.max(PartnerFeatureRequest.capacity_after)).where(
        PartnerFeatureRequest.tenant_id == tenant_id, PartnerFeatureRequest.feature_key == 'additional_services',
        PartnerFeatureRequest.status.in_(['approved', 'payment_received']),
    )) or 1)
    current_count = int(await db.scalar(
        select(func.count(ParkingService.id))
        .join(Parking, Parking.id == ParkingService.parking_id)
        .where(Parking.tenant_id == tenant_id)
    ) or 0)
    paid, price, enabled = await _feature_request_price(db, tenant_id, 'additional_services')
    capacity = (max(current_count, approved_capacity) if enabled else max(current_count, 1)) if paid else 1_000_000
    if requested_total > capacity:
        raise HTTPException(status_code=402, detail={
            'code': 'feature_slots_required', 'feature_key': 'additional_services',
            'quantity': requested_total - capacity, 'unit_price': price,
            'message': 'O primeiro serviço está incluído. Solicite vagas adicionais para cadastrar mais serviços.',
        })


async def _ensure_unit_capacity(db: AsyncSession, tenant_id: str):
    total = int(await db.scalar(select(func.count(Parking.id)).where(Parking.tenant_id == tenant_id)) or 0)
    approved_capacity = int(await db.scalar(select(func.max(PartnerFeatureRequest.capacity_after)).where(
        PartnerFeatureRequest.tenant_id == tenant_id, PartnerFeatureRequest.feature_key == 'additional_units',
        PartnerFeatureRequest.status.in_(['approved', 'payment_received']),
    )) or 1)
    paid, price, enabled = await _feature_request_price(db, tenant_id, 'additional_units')
    capacity = (max(total, approved_capacity) if enabled else max(total, 1)) if paid else 1_000_000
    if total >= capacity:
        raise HTTPException(status_code=402, detail={
            'code': 'feature_slots_required', 'feature_key': 'additional_units',
            'quantity': 1, 'unit_price': price,
            'message': 'Solicite uma unidade adicional para cadastrar outro estacionamento.',
        })


def _ensure_parking_manager(user: User):
    if user.role not in {
        UserRoleEnum.PARTNER_MANAGER,
        UserRoleEnum.PARKING_ADMIN,
    }:
        raise HTTPException(status_code=403, detail="Insufficient permissions")

    if not user.tenant_id:
        raise HTTPException(status_code=403, detail="Tenant required")


def _operator_response(user: User) -> PartnerOperatorResponse:
    return PartnerOperatorResponse(
        id=user.id,
        name=user.name,
        email=user.email,
        phone=user.phone,
        cpf=user.cpf,
        role=user.role.value,
        permissions=_user_permissions(user),
        is_active=user.is_active,
        created_at=user.created_at.isoformat() + "Z",
        requires_shift=user.requires_shift,
        commission_type=user.commission_type or "percentage",
        commission_value=user.commission_value if user.commission_value is not None else user.commission_percentage,
        salary_amount=user.salary_amount,
    )


def _permission_profile_payload(profile: PartnerPermissionProfile) -> dict:
    try:
        permissions = json.loads(profile.permissions or "[]")
    except json.JSONDecodeError:
        permissions = []
    return {
        "id": profile.id,
        "name": profile.name,
        "scope": profile.scope,
        "permissions": permissions if isinstance(permissions, list) else [],
        "is_active": bool(profile.is_active),
    }


def _schedule_local(value: datetime) -> datetime:
    """Schedule times are wall-clock times in Brazil; DB stores them as naive local values."""
    if value.tzinfo is None:
        return value
    return value.astimezone(ZoneInfo("America/Sao_Paulo")).replace(tzinfo=None)


def _now_schedule_local() -> datetime:
    return datetime.now(ZoneInfo("America/Sao_Paulo")).replace(tzinfo=None)


async def _ensure_operator_has_no_shift_conflict(
    db: AsyncSession, operator_id: str, starts_at: datetime, ends_at: datetime,
    exclude_shift_id: str | None = None,
) -> None:
    query = select(OperatorWorkShift.id).where(
        OperatorWorkShift.operator_id == operator_id,
        OperatorWorkShift.starts_at < ends_at,
        OperatorWorkShift.ends_at > starts_at,
    )
    if exclude_shift_id:
        query = query.where(OperatorWorkShift.id != exclude_shift_id)
    conflict = await db.scalar(query.limit(1))
    if conflict:
        raise HTTPException(status_code=409, detail="Este operador já possui um turno sobreposto em outra unidade ou nesta mesma unidade.")


async def _ensure_operator_on_parking_shift(
    db: AsyncSession, operator_id: str, parking_id: str,
) -> None:
    operator = await db.get(User, operator_id)
    if operator is not None and not operator.requires_shift:
        return
    now = _now_schedule_local()
    shift_id = await db.scalar(select(OperatorWorkShift.id).where(
        OperatorWorkShift.operator_id == operator_id,
        OperatorWorkShift.parking_id == parking_id,
        OperatorWorkShift.starts_at <= now,
        OperatorWorkShift.ends_at >= now,
    ).limit(1))
    if shift_id is not None:
        return

    # Se não houver turno exato agendado no minuto, permite se o operador estiver associado à unidade pelo gestor
    assignment_id = await db.scalar(select(OperatorParkingAssignment.id).where(
        OperatorParkingAssignment.operator_id == operator_id,
        OperatorParkingAssignment.parking_id == parking_id,
    ).limit(1))
    if assignment_id is not None:
        return

    raise HTTPException(status_code=403, detail="Você só pode operar unidades para as quais foi autorizado ou escalado pelo gestor.")


def _guide_service_payload(service: GuideService) -> dict:
    return {
        'id': service.id,
        'name': service.name,
        'description': service.description,
        'price': service.price,
        'duration_minutes': service.duration_minutes,
        'schedule': json.loads(service.schedule) if service.schedule else {},
        'is_active': service.is_active,
    }


def _user_permissions(user: User) -> list[str]:
    if user.role in {
        UserRoleEnum.PARTNER_MANAGER,
        UserRoleEnum.PARKING_ADMIN,
        UserRoleEnum.SUPER_ADMIN,
    }:
        return OWNER_PERMISSIONS

    if user.role == UserRoleEnum.SYSTEM_ADMIN_OPERATOR:
        return _operator_permissions(user)

    if user.role == UserRoleEnum.OPERATOR:
        return _operator_permissions(user)

    return []


def _operator_permissions(user: User) -> list[str]:
    if user.permissions:
        try:
            values = json.loads(user.permissions)
        except json.JSONDecodeError:
            values = DEFAULT_OPERATOR_PERMISSIONS
        if isinstance(values, list):
            return [item for item in values if isinstance(item, str) and item in OPERATOR_PERMISSION_LABELS]
    return DEFAULT_OPERATOR_PERMISSIONS


def _require_operator_permission(user: User, permission: str) -> None:
    """Apply granular rules to operators while preserving manager access."""
    if user.role != UserRoleEnum.OPERATOR:
        return
    if permission not in _user_permissions(user):
        raise HTTPException(status_code=403, detail={
            'code': 'permission_denied',
            'permission': permission,
            'message': 'Seu perfil não possui esta permissão.',
        })


def _is_valid_email(value: str) -> bool:
    return bool(re.match(r"^[^\s@]+@[^\s@]+\.[^\s@]+$", value.strip()))


def _is_valid_phone(value: str) -> bool:
    digits = re.sub(r"\D", "", value)
    return 10 <= len(digits) <= 11


def _is_valid_password(value: str) -> bool:
    return (
        len(value) >= 8
        and bool(re.search(r"[A-Z]", value))
        and bool(re.search(r"[a-z]", value))
        and bool(re.search(r"[^A-Za-z0-9]", value))
    )


async def _ensure_parking_partner(db: AsyncSession, user: User):
    _ensure_parking_manager(user)
    await _ensure_parking_profile(db, user)


async def _ensure_partner_manager(db: AsyncSession, user: User):
    """Authorize team management for any approved partner service."""
    _ensure_parking_manager(user)
    if not user.tenant_id:
        raise HTTPException(status_code=403, detail="Tenant required")
    profile = await db.scalar(select(PartnerProfile).where(
        PartnerProfile.tenant_id == user.tenant_id,
        PartnerProfile.approval_status == "approved",
    ))
    rental = await db.scalar(select(RentalCompany.id).where(
        RentalCompany.tenant_id == user.tenant_id,
        RentalCompany.is_active.is_(True),
    ))
    if profile is None and rental is None:
        raise HTTPException(status_code=403, detail="Partner service required")


async def _ensure_shift_partner(db: AsyncSession, user: User, require_manager: bool = True):
    """Authorize schedule management for any approved service unit."""
    if require_manager:
        _ensure_parking_manager(user)
    elif user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.PARKING_ADMIN, UserRoleEnum.OPERATOR}:
        raise HTTPException(status_code=403, detail="Insufficient permissions")
    if not user.tenant_id:
        raise HTTPException(status_code=403, detail="Tenant required")
    profile = await db.scalar(select(PartnerProfile).where(
        PartnerProfile.tenant_id == user.tenant_id,
        PartnerProfile.approval_status == "approved",
    ))
    rental_company = await db.scalar(select(RentalCompany.id).where(
        RentalCompany.tenant_id == user.tenant_id,
        RentalCompany.is_active.is_(True),
    ))
    if profile is None and rental_company is None:
        raise HTTPException(status_code=403, detail="Partner service required")
    if require_manager:
        await _ensure_partner_feature(db, user, "team_management")


async def _ensure_parking_staff(db: AsyncSession, user: User):
    if user.role not in {
        UserRoleEnum.PARTNER_MANAGER,
        UserRoleEnum.PARKING_ADMIN,
        UserRoleEnum.OPERATOR,
    }:
        raise HTTPException(status_code=403, detail="Insufficient permissions")

    if not user.tenant_id:
        raise HTTPException(status_code=403, detail="Tenant required")

    await _ensure_parking_profile(db, user)
    if user.role == UserRoleEnum.OPERATOR:
        open_cash = await db.scalar(select(PartnerCashSession.id).where(
            PartnerCashSession.operator_id == user.id,
            PartnerCashSession.status == "open",
        ).limit(1))
        if open_cash is None:
            raise HTTPException(status_code=403, detail="Abra o caixa do turno para acessar a operação")


async def _ensure_any_partner_staff(db: AsyncSession, user: User):
    """Allow partner users to load shared team screens for any service type."""
    if user.role not in {
        UserRoleEnum.PARTNER_MANAGER,
        UserRoleEnum.PARKING_ADMIN,
        UserRoleEnum.OPERATOR,
    }:
        raise HTTPException(status_code=403, detail="Insufficient permissions")
    if not user.tenant_id:
        raise HTTPException(status_code=403, detail="Tenant required")
    profile = await db.scalar(select(PartnerProfile).where(
        PartnerProfile.tenant_id == user.tenant_id,
        PartnerProfile.approval_status == "approved",
    ))
    rental_company = await db.scalar(select(RentalCompany.id).where(
        RentalCompany.tenant_id == user.tenant_id,
        RentalCompany.is_active.is_(True),
    ))
    if profile is None and rental_company is None:
        raise HTTPException(status_code=403, detail="Partner service required")
    if user.role != UserRoleEnum.OPERATOR:
        await _ensure_partner_feature(db, user, "team_management")


async def _ensure_parking_profile(db: AsyncSession, user: User):
    if not user.tenant_id:
        raise HTTPException(status_code=403, detail="Tenant required")

    profile_result = await db.execute(
        select(PartnerProfile).where(PartnerProfile.tenant_id == user.tenant_id)
    )
    profile = profile_result.scalar_one_or_none()

    if not profile or profile.service_type != "parking":
        raise HTTPException(status_code=403, detail="Parking partner required")


def _parking_layout_payload(
    parking: ParkingManagementResponse,
    reservations: list[tuple[Reservation, Vehicle | None, User | None]],
):
    active_reservations = [
        item
        for item in reservations
        if item[0].status in {"pre_reserved", "confirmed", "checked_in"}
    ]
    cancelled = [item for item in reservations if item[0].status == "cancelled"]
    active_by_slot: dict[str, tuple[Reservation, Vehicle | None, User | None]] = {}
    fallback_reservations: list[tuple[Reservation, Vehicle | None, User | None]] = []
    for item in active_reservations:
        reservation = item[0]
        if reservation.spot_code:
            active_by_slot[reservation.spot_code] = item
        else:
            fallback_reservations.append(item)

    reserved = [
        item for item in active_reservations if item[0].status != "checked_in"
    ]
    occupied = [
        item for item in active_reservations if item[0].status == "checked_in"
    ]
    pre_reserved_amount = sum(
        item[0].final_total
        for item in active_reservations
        if item[0].status == "pre_reserved"
    )
    confirmed_amount = sum(
        item[0].final_total
        for item in active_reservations
        if item[0].status == "confirmed"
    )
    checked_in_amount = sum(
        item[0].final_total
        for item in active_reservations
        if item[0].status == "checked_in"
    )
    cancelled_amount = sum(item[0].final_total for item in cancelled)
    pending_payment_amount = sum(
        item[0].final_total
        for item in active_reservations
        if item[0].payment_status != "paid"
    )
    paid_amount = sum(
        item[0].final_total
        for item in active_reservations
        if item[0].payment_status == "paid"
    )
    services_amount_by_status = {
        "pre_reserved": sum(
            item[0].services_amount
            for item in active_reservations
            if item[0].status == "pre_reserved"
        ),
        "confirmed": sum(
            item[0].services_amount
            for item in active_reservations
            if item[0].status == "confirmed"
        ),
        "checked_in": sum(
            item[0].services_amount
            for item in active_reservations
            if item[0].status == "checked_in"
        ),
        "cancelled": sum(item[0].services_amount for item in cancelled),
    }
    slots = []
    fallback_index = 0

    for index in range(1, parking.total_spots + 1):
        code = f"V{index:03d}"
        blocked_codes = set(parking.blocked_spots)
        assigned = active_by_slot.get(code)
        if assigned is None and fallback_index < len(fallback_reservations):
            assigned = fallback_reservations[fallback_index]
            fallback_index += 1

        slot_type = _slot_type(index, parking)
        if assigned is None:
            slots.append(
                {
                    "code": code,
                    "type": slot_type,
                    "status": "blocked" if code in blocked_codes else "free",
                    "reservation": None,
                }
            )
            continue

        reservation, vehicle, customer = assigned
        status = "occupied" if reservation.status == "checked_in" else "pre_reserved"
        slots.append(
            _slot_payload(code, slot_type, status, reservation, vehicle, customer, parking)
        )

    return {
        "id": parking.id,
        "name": parking.name,
        "uncovered_pricing": {
            "first_hour_price": parking.uncovered_pricing.first_hour_price,
            "additional_hour_price": parking.uncovered_pricing.additional_hour_price,
            "daily_price": parking.uncovered_pricing.daily_price,
            "weekly_price": parking.uncovered_pricing.weekly_price,
            "monthly_price": parking.uncovered_pricing.monthly_price,
        },
        "covered_pricing": {
            "first_hour_price": parking.covered_pricing.first_hour_price,
            "additional_hour_price": parking.covered_pricing.additional_hour_price,
            "daily_price": parking.covered_pricing.daily_price,
            "weekly_price": parking.covered_pricing.weekly_price,
            "monthly_price": parking.covered_pricing.monthly_price,
        },
        "category_pricing": {
            key: value.model_dump() for key, value in parking.category_pricing.items()
        },
        "total_spots": parking.total_spots,
        "available_spots": sum(1 for slot in slots if slot["status"] == "free"),
        "pre_reserved_spots": len(reserved),
        "occupied_spots": len(occupied),
        "cancelled_spots": len(cancelled),
        "pre_reserved_amount": pre_reserved_amount,
        "confirmed_amount": confirmed_amount,
        "checked_in_amount": checked_in_amount,
        "cancelled_amount": cancelled_amount,
        "pending_payment_amount": pending_payment_amount,
        "paid_amount": paid_amount,
        "services_amount_by_status": services_amount_by_status,
        "slots": slots,
    }


def _slot_payload(
    code: str,
    slot_type: str,
    status: str,
    reservation: Reservation,
    vehicle: Vehicle | None,
    customer: User | None,
    parking: ParkingManagementResponse,
):
    checkout_excess_minutes, checkout_excess_amount = _checkout_excess_preview(
        reservation,
        slot_type,
        parking,
    )
    if reservation.checkout_excess_paid_at is not None:
        checkout_excess_amount = reservation.checkout_excess_amount

    return {
        "code": reservation.spot_code or code,
        "type": slot_type,
        "status": status,
        "reservation": {
            "id": reservation.id,
            "status": reservation.status,
            "payment_status": reservation.payment_status,
            "spot_type": reservation.spot_type,
            "pricing_plan": reservation.pricing_plan,
            "duration_hours": reservation.duration_hours,
            "base_amount": reservation.base_amount,
            "services_amount": reservation.services_amount,
            "platform_fee_amount": reservation.platform_fee_amount,
            "guide_user_id": reservation.guide_user_id,
            "guide_commission_amount": reservation.guide_commission_amount,
            "guide_platform_fee_amount": reservation.guide_platform_fee_amount,
            "guide_payout_amount": reservation.guide_payout_amount,
            "final_total": reservation.final_total,
            "selected_services": _reservation_services(reservation),
            "customer_name": "Cliente avulso" if reservation.walk_in_plate else (customer.name if customer else "Cliente nao informado"),
            "customer_phone": reservation.walk_in_phone or (customer.phone if customer else None),
            "vehicle_plate": vehicle.plate if vehicle else reservation.walk_in_plate,
            "vehicle_label": f"{vehicle.brand} {vehicle.model}" if vehicle else None,
            "route_minutes": reservation.route_minutes,
            "created_at": _utc_iso(reservation.created_at),
            "checked_in_at": _utc_iso(reservation.checked_in_at),
            "arrival_estimate_at": _utc_iso(
                reservation.arrival_estimate_at
                or reservation.created_at + timedelta(minutes=reservation.route_minutes)
            ),
            "is_manual_arrival": reservation.is_manual_arrival,
            "hold_expires_at": _utc_iso(reservation.hold_expires_at),
            "cancelled_at": _utc_iso(reservation.cancelled_at),
            "cancellation_fee_amount": reservation.cancellation_fee_amount,
            "cancellation_credit_amount": reservation.cancellation_credit_amount,
            "checkout_grace_minutes": reservation.checkout_grace_minutes,
            "checkout_excess_minutes": checkout_excess_minutes,
            "checkout_excess_amount": checkout_excess_amount,
            "checkout_excess_paid_at": _utc_iso(reservation.checkout_excess_paid_at),
        },
    }


def _slot_type(index: int, parking: ParkingManagementResponse) -> str:
    return physical_spot_type(index, parking)


def _reservation_services(reservation: Reservation) -> list[dict]:
    if not reservation.selected_services_snapshot:
        return []

    try:
        services = json.loads(reservation.selected_services_snapshot)
    except json.JSONDecodeError:
        return []

    return services if isinstance(services, list) else []


def _checkout_excess_preview(
    reservation: Reservation,
    slot_type: str,
    parking: ParkingManagementResponse,
) -> tuple[int, float]:
    if (
        reservation.status != "checked_in"
        or reservation.checked_in_at is None
        or reservation.pricing_plan != "hourly"
    ):
        return reservation.checkout_excess_minutes, reservation.checkout_excess_amount

    elapsed_minutes = max(
        int(
            (
                datetime.utcnow() - reservation.checked_in_at.replace(tzinfo=None)
            ).total_seconds()
            // 60
        ),
        0,
    )
    grace_minutes = reservation.checkout_grace_minutes or 10
    included_minutes = reservation.duration_hours * 60 + grace_minutes
    excess_minutes = max(elapsed_minutes - included_minutes, 0)
    if excess_minutes == 0:
        return 0, 0

    configured = parking.category_pricing.get(reservation.spot_type)
    if configured:
        hourly_amount = configured.additional_hour_price or configured.first_hour_price
    elif reservation.spot_type in {"covered", "vip"}:
        hourly_amount = parking.covered_pricing.additional_hour_price
    else:
        hourly_amount = parking.uncovered_pricing.additional_hour_price
    return excess_minutes, round(ceil(excess_minutes / 60) * hourly_amount, 2)


def _ensure_partner_user(user: User):
    if user.role not in {
        UserRoleEnum.PARTNER_MANAGER,
        UserRoleEnum.PARKING_ADMIN,
        UserRoleEnum.OPERATOR,
        UserRoleEnum.TOUR_GUIDE,
        UserRoleEnum.SUPER_ADMIN,
    }:
        raise HTTPException(status_code=403, detail="Insufficient permissions")

    if not user.tenant_id:
        raise HTTPException(status_code=403, detail="Tenant required")


@router.get("/fee-statement")
async def partner_fee_statement(db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    await _ensure_parking_partner(db, current_user)
    debts = (await db.scalars(select(PartnerFeeDebt).where(
        PartnerFeeDebt.tenant_id == current_user.tenant_id
    ).order_by(PartnerFeeDebt.created_at.desc()))).all()
    settlements = (await db.execute(select(PartnerFeeSettlement, PartnerFeeDebt).join(
        PartnerFeeDebt, PartnerFeeDebt.id == PartnerFeeSettlement.debt_id
    ).where(PartnerFeeDebt.tenant_id == current_user.tenant_id))).all()
    return {
        "pending_total": float(sum(d.remaining_amount for d in debts)),
        "debts": [{"id": d.id, "reservation_id": d.reservation_id,
            "description": d.description, "amount": float(d.amount),
            "remaining_amount": float(d.remaining_amount),
            "created_at": d.created_at.isoformat() + "Z"} for d in debts],
        "settlements": [{"debt_id": s.debt_id, "payment_id": s.payment_id,
            "reservation_id": d.reservation_id, "amount": float(s.amount),
            "created_at": s.created_at.isoformat() + "Z"} for s, d in settlements],
    }
