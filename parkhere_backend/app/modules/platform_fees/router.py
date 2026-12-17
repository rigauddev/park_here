import html
import json
from pathlib import Path
from datetime import datetime, timedelta
from urllib.parse import quote
from uuid import uuid4
from fastapi import APIRouter, Depends, HTTPException, Query
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_db
from app.core.dependencies import get_current_user
from app.modules.platform_fees.models import (
    PlatformFee,
    PartnerPlatformFee,
    ParkingPlatformFee,
    PartnerFeatureEntitlement,
    PartnerFeatureRequest as PartnerFeatureRequestModel,
    EmailTemplate,
    AdminAuditLog,
)
from app.modules.platform_fees.feature_catalog import feature_by_key, features_for_service_type
from app.modules.users.models.user_model_role_enum import UserRoleEnum
from app.modules.tenants.models.tenant_models import Tenant
from app.modules.tenants.models.tenant_model_status_enum import TenantStatusEnum
from app.modules.parkings.models import Parking, ParkingService
from app.modules.parkings.convenience_models import ParkingConvenienceSale
from app.modules.reservations.models import Reservation
from app.modules.rentals.models import RentalCompany, RentalReservation
from app.modules.sports_fields.models import SportsField, SportsFieldReservation
from app.modules.tourism.models import TourismReservation, TourismUnit
from app.modules.users.models.user_model import User
from app.modules.partners.operator_package_models import OperatorPackageRequest
from app.modules.partners.models import PartnerProfile
from app.modules.partners.permission_profile_models import PartnerPermissionProfile
from app.modules.partners.document_models import PartnerDocument
from app.modules.partners.guide_service_models import GuideService
from app.core.email_service import EmailService
from app.core.security import hash_password
from app.core.config import settings
from app.core.mfa_service import create_first_access_token

router = APIRouter(prefix='/admin/platform-fees', tags=['Platform fees'])


class PlatformFeeRequest(BaseModel):
    service_type: str
    fee_mode: str = 'hybrid'
    fixed_amount: float = Field(default=0, ge=0)
    percentage: float = Field(default=0, ge=0, le=100)
    min_fee: float = Field(default=0, ge=0)
    max_fee: float | None = Field(default=None, ge=0)
    is_active: bool = True


class UserActiveRequest(BaseModel):
    is_active: bool
    reason: str | None = Field(default=None, min_length=5, max_length=1000)


class PartnerMapVisibilityRequest(BaseModel):
    is_visible: bool

class SystemAdminUserCreateRequest(BaseModel):
    name: str = Field(min_length=2, max_length=255)
    email: str = Field(min_length=5, max_length=255)
    cpf: str | None = None
    role: str = 'system_admin_operator'
    permissions: list[str] = Field(default_factory=list)


class PartnerUserCreateByAdminRequest(BaseModel):
    """User creation used by platform administrators for partner onboarding.

    Partner managers/operators are always created inactive. Activation remains
    an explicit action in the partner team screen, matching the normal
    partner-created user flow.
    """
    name: str = Field(min_length=2, max_length=255)
    email: str = Field(min_length=5, max_length=255)
    phone: str | None = Field(default=None, max_length=30)
    cpf: str | None = Field(default=None, max_length=14)
    role: str = Field(pattern="^(partner_manager|operator)$")
    password: str | None = Field(default=None, min_length=8, max_length=128)
    permissions: list[str] = Field(default_factory=list)
    commission_type: str = Field(default="percentage", pattern="^(percentage|fixed)$")
    commission_value: float | None = Field(default=None, ge=0)
    salary_amount: float | None = Field(default=None, ge=0)
    requires_shift: bool = True

class SystemPermissionProfileRequest(BaseModel):
    name: str = Field(min_length=2, max_length=100)
    permissions: list[str] = Field(default_factory=list)

SYSTEM_PERMISSION_LABELS = {
    'partners.view': 'Visualizar parceiros',
    'partners.edit': 'Editar parceiros',
    'partners.delete': 'Desativar parceiros',
    'customers.view': 'Visualizar clientes',
    'customers.edit': 'Editar clientes',
    'reports.view': 'Visualizar relatórios',
    'support.manage': 'Atender suporte',
    'fees.manage': 'Gerenciar taxas e planos',
    'features.manage': 'Gerenciar funcionalidades',
}


class OperatorCapacityRequest(BaseModel):
    operator_limit: int = Field(ge=0, le=10000)


class PartnerFeatureRequest(BaseModel):
    is_enabled: bool
    is_paid: bool = False
    price: float = Field(default=0, ge=0)
    billing_prices: dict[str, float] = Field(default_factory=dict)
    billing_period: str = 'monthly'
    payment_terms: dict = Field(default_factory=dict)
    notes: str | None = Field(default=None, max_length=500)


class EmailTemplateRequest(BaseModel):
    display_name: str = Field(min_length=2, max_length=120)
    subject: str = Field(min_length=3, max_length=255)
    header_html: str
    body_html: str
    footer_html: str
    is_active: bool = True


class ParkingUnitUpdateRequest(BaseModel):
    name: str | None = Field(default=None, min_length=2, max_length=255)
    address: str | None = Field(default=None, min_length=3, max_length=255)
    city: str | None = Field(default=None, min_length=2, max_length=120)
    lat: float | None = Field(default=None, ge=-90, le=90)
    lng: float | None = Field(default=None, ge=-180, le=180)


class PartnerApprovalRequest(BaseModel):
    stage: str = Field(pattern='^(documents|inspection)$')
    decision: str = Field(pattern='^(approve|reject)$')


def _ensure_admin(user: User) -> None:
    if user.role != UserRoleEnum.SUPER_ADMIN:
        raise HTTPException(status_code=403, detail='System administrator required')


@router.get('/permission-profiles')
async def list_system_permission_profiles(db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _ensure_admin(current_user)
    rows = (await db.scalars(select(PartnerPermissionProfile).where(
        PartnerPermissionProfile.scope == 'system',
        PartnerPermissionProfile.is_active.is_(True),
    ).order_by(PartnerPermissionProfile.name))).all()
    return [{
        'id': row.id, 'name': row.name, 'scope': row.scope,
        'permissions': json.loads(row.permissions or '[]'), 'is_active': row.is_active,
    } for row in rows]


@router.post('/permission-profiles', status_code=201)
async def create_system_permission_profile(data: SystemPermissionProfileRequest, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _ensure_admin(current_user)
    invalid = [item for item in data.permissions if item not in SYSTEM_PERMISSION_LABELS]
    if invalid:
        raise HTTPException(status_code=422, detail=f"Permissões inválidas: {', '.join(invalid)}")
    row = PartnerPermissionProfile(
        tenant_id=None, scope='system', name=data.name.strip(),
        permissions=json.dumps(sorted(set(data.permissions))),
    )
    db.add(row)
    await db.commit()
    await db.refresh(row)
    _audit(db, current_user, 'system.permission_profile.created', 'permission_profile', row.id, None, {'after': {'name': row.name, 'permissions': data.permissions}})
    await db.commit()
    return {'id': row.id, 'name': row.name, 'scope': row.scope, 'permissions': data.permissions, 'is_active': True}


@router.get('/system-users')
async def list_system_users(db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _ensure_admin(current_user)
    users = (await db.scalars(select(User).where(User.role.in_([
        UserRoleEnum.SUPER_ADMIN, UserRoleEnum.SYSTEM_ADMIN_OPERATOR,
    ])).order_by(User.created_at.desc()))).all()
    return [{
        'id': user.id, 'name': user.name, 'email': user.email,
        'role': user.role.value, 'permissions': json.loads(user.permissions or '[]'),
        'is_active': user.is_active, 'email_verified': user.email_verified,
        'must_change_password': bool(user.must_change_password),
    } for user in users]


@router.post('/system-users', status_code=201)
async def create_system_user(
    data: SystemAdminUserCreateRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_admin(current_user)
    email = data.email.strip().lower()
    if '@' not in email or '.' not in email.split('@')[-1]:
        raise HTTPException(status_code=422, detail='Informe um e-mail válido para o MFA')
    if data.role != UserRoleEnum.SYSTEM_ADMIN_OPERATOR.value:
        raise HTTPException(status_code=422, detail='Perfil administrativo inválido')
    if await db.scalar(select(User.id).where(User.email == email)):
        raise HTTPException(status_code=409, detail='E-mail já cadastrado')
    user = User(
        name=data.name.strip(), firt_name=data.name.strip().split()[0],
        email=email, password_hash=hash_password(uuid4().hex),
        role=UserRoleEnum.SYSTEM_ADMIN_OPERATOR, permissions=json.dumps(data.permissions),
        is_active=False, email_verified=False, must_change_password=True,
        temporary_password_expires_at=datetime.utcnow() + timedelta(hours=48),
    )
    db.add(user)
    await db.commit()
    await db.refresh(user)
    _audit(db, current_user, 'system_user_created', 'user', user.id, None, {'role': user.role.value})
    await db.commit()
    activation_token = create_first_access_token(user.id)
    activation_url = f"{settings.PUBLIC_APP_URL.rstrip('/')}?activate_token={quote(activation_token, safe='')}"
    delivered = EmailService.send_email(
        user.email,
        'Acesso à gestão do ServiceHub',
        (
            f"<p>Olá, {html.escape(user.name)}.</p>"
            "<p>Seu usuário de gestão foi criado. Um administrador precisa ativar o acesso; "
            "depois disso, use o link abaixo para definir sua senha em até 48 horas:</p>"
            f'<p><a href="{html.escape(activation_url, quote=True)}">Definir senha e ativar acesso</a></p>'
        ),
    )
    return {'id': user.id, 'name': user.name, 'email': user.email, 'role': user.role.value, 'is_active': False, 'email_verified': False, 'activation_email_sent': bool(delivered)}


@router.post('/partners/{tenant_id}/users', status_code=201)
async def create_partner_user_by_admin(
    tenant_id: str,
    data: PartnerUserCreateByAdminRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Create an operator/manager for a partner from the admin console.

    This deliberately uses the same inactive-first rule as the partner team
    endpoints, but allows platform support to repair/onboard a tenant without
    impersonating its manager.  The temporary password is returned once so the
    admin can deliver it through the approved channel; it is never persisted
    in plaintext.
    """
    _ensure_admin(current_user)
    tenant = await db.get(Tenant, tenant_id)
    if tenant is None or tenant.deleted_at is not None:
        raise HTTPException(status_code=404, detail="Parceiro não encontrado")

    if data.role == UserRoleEnum.PARTNER_MANAGER.value:
        manager_count = await db.scalar(select(func.count(User.id)).where(
            User.tenant_id == tenant_id,
            User.role == UserRoleEnum.PARTNER_MANAGER,
            User.deleted_at.is_(None),
        )) or 0
        if int(manager_count) >= 4:
            raise HTTPException(status_code=409, detail="Limite de 4 gestores por parceiro atingido")

    email = data.email.strip().lower()
    if '@' not in email or '.' not in email.rsplit('@', 1)[-1]:
        raise HTTPException(status_code=422, detail="Informe um e-mail válido")
    if await db.scalar(select(User.id).where(User.email == email)):
        raise HTTPException(status_code=409, detail="E-mail já cadastrado")

    import re
    phone = re.sub(r"\D", "", data.phone or "") or None
    cpf = re.sub(r"\D", "", data.cpf or "") or None
    if phone and await db.scalar(select(User.id).where(User.phone == phone)):
        raise HTTPException(status_code=409, detail="Telefone já cadastrado")
    if cpf and await db.scalar(select(User.id).where(User.cpf == cpf)):
        raise HTTPException(status_code=409, detail="CPF já cadastrado")

    temporary_password = data.password or uuid4().hex[:12] + "!A"
    permissions = data.permissions or ([] if data.role == UserRoleEnum.PARTNER_MANAGER.value else [
        "reservations.view", "reservations.create", "reservations.cancel_own",
        "checkin.own", "checkout.own", "payments.receive", "convenience.view",
        "convenience.sell",
    ])
    user = User(
        tenant_id=tenant_id,
        name=data.name.strip(),
        firt_name=data.name.strip().split()[0],
        email=email,
        password_hash=hash_password(temporary_password),
        phone=phone,
        cpf=cpf,
        phone_verified=False,
        email_verified=False,
        role=UserRoleEnum.PARTNER_MANAGER if data.role == UserRoleEnum.PARTNER_MANAGER.value else UserRoleEnum.OPERATOR,
        permissions=json.dumps(permissions),
        is_active=False,
        must_change_password=True,
        temporary_password_expires_at=datetime.utcnow() + timedelta(hours=48),
        requires_shift=data.requires_shift if data.role == UserRoleEnum.OPERATOR.value else False,
        commission_type=data.commission_type,
        commission_value=data.commission_value,
        commission_percentage=data.commission_value if data.commission_type == "percentage" else None,
        salary_amount=data.salary_amount,
    )
    db.add(user)
    await db.commit()
    await db.refresh(user)
    _audit(db, current_user, 'partner_user_created_by_admin', 'user', user.id, None, {
        'tenant_id': tenant_id, 'role': user.role.value, 'is_active': False,
    })
    await db.commit()
    return {
        'id': user.id, 'tenant_id': tenant_id, 'name': user.name,
        'email': user.email, 'role': user.role.value, 'is_active': False,
        'requires_shift': user.requires_shift,
        'temporary_password': temporary_password,
        'temporary_password_expires_at': user.temporary_password_expires_at,
    }


def _normalise_payment_terms(value: dict | None) -> dict:
    """Validate the two supported recurring plans and return a safe snapshot."""
    value = value or {}
    allowed_methods = {'pix', 'credit_card', 'debit_card'}
    result = {}
    for period, default_months in (('monthly', 6), ('annual', 12)):
        raw = value.get(period) or {}
        if not isinstance(raw, dict):
            raise HTTPException(status_code=422, detail='Configuração de cobrança inválida')
        months = int(raw.get('minimum_months', default_months))
        if period == 'monthly' and months < 6:
            raise HTTPException(status_code=422, detail='O plano mensal exige contratação mínima de 6 meses')
        if period == 'annual' and months < 12:
            months = 12
        installments = int(raw.get('installments', 1))
        if installments < 1 or installments > 24:
            raise HTTPException(status_code=422, detail='Quantidade de parcelas inválida')
        discounts = raw.get('discounts') or {}
        if not isinstance(discounts, dict):
            raise HTTPException(status_code=422, detail='Descontos por meio de pagamento inválidos')
        clean_discounts = {}
        for method, discount in discounts.items():
            if method not in allowed_methods:
                raise HTTPException(status_code=422, detail='Meio de pagamento inválido nos descontos')
            discount = float(discount)
            if discount < 0 or discount > 100:
                raise HTTPException(status_code=422, detail='Desconto deve estar entre 0 e 100%')
            clean_discounts[method] = discount
        result[period] = {
            'minimum_months': months,
            'installments': installments,
            'discounts': clean_discounts,
            'trial_enabled': bool(raw.get('trial_enabled', False)),
            'trial_days': min(max(int(raw.get('trial_days', 30)), 1), 90),
        }
    return result


def _audit(db: AsyncSession, actor: User, action: str, target_type: str,
           target_id: str, tenant_id: str | None, details: dict):
    db.add(AdminAuditLog(
        actor_id=actor.id,
        tenant_id=tenant_id,
        action=action,
        target_type=target_type,
        target_id=target_id,
        details=json.dumps(details, ensure_ascii=False, default=str),
    ))


@router.get('')
async def list_platform_fees(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_admin(current_user)
    # Module-specific reservation rows are legacy aliases. They resolve to
    # the canonical customer/partner reservation policy in the calculator,
    # but must not be shown as additional administrative fees in the panel.
    legacy_reservation_types = (
        'vehicle_rental_customer', 'vehicle_rental_partner',
        'tourism_customer', 'tourism_partner',
    )
    rows = (await db.scalars(
        select(PlatformFee)
        .where(~PlatformFee.service_type.in_(legacy_reservation_types))
        .order_by(PlatformFee.service_type)
    )).all()
    return [_fee_payload(row) for row in rows]


@router.get('/overview')
async def admin_overview(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_admin(current_user)
    tenants = (await db.scalars(select(Tenant))).all()
    parkings = (await db.scalars(select(Parking))).all()
    users = (await db.scalars(select(User))).all()
    profiles = (await db.scalars(select(PartnerProfile))).all()
    city_rows = {}
    for parking in parkings:
        city = (parking.city or '').strip() or 'Não informado'
        item = city_rows.setdefault(city, {'city': city, 'parkings': 0, 'active_parkings': 0})
        item['parkings'] += 1
        item['active_parkings'] += int(bool(parking.is_active))
    return {
        'companies': len(tenants),
        'parkings': len(parkings),
        'active_parkings': sum(1 for item in parkings if item.is_active),
        'users': len(users),
        'customers': sum(1 for user in users if user.role == UserRoleEnum.CUSTOMER),
        'partners': len(profiles),
        'partner_categories': {category: sum(1 for profile in profiles if profile.service_type == category) for category in ('parking', 'tour_guide', 'car_wash', 'hotel', 'restaurant', 'tourism_company', 'transport')},
        'cities': list(city_rows.values()),
    }


def _admin_financial_line(
    *,
    tenant_id: str,
    partner_name: str,
    service_type: str,
    paid_amount: float,
    pending_amount: float,
    platform_fees: float,
    operations_paid: int,
    operations_pending: int,
    partner_payable: float | None = None,
) -> dict:
    """Normalize each module without treating its rows as parking rows."""
    paid_amount = round(paid_amount, 2)
    pending_amount = round(pending_amount, 2)
    platform_fees = round(platform_fees, 2)
    return {
        "tenant_id": tenant_id,
        "partner_name": partner_name,
        "service_type": service_type,
        "received": paid_amount,
        "accounts_receivable": pending_amount,
        "platform_fees_received": platform_fees,
        # A split/provider settlement may still be pending. This is the amount
        # due to the partner, not a claim that it has already been transferred.
        "partner_payable": round(
            max(0, partner_payable if partner_payable is not None else paid_amount - platform_fees),
            2,
        ),
        "operations_paid": operations_paid,
        "operations_pending": operations_pending,
    }


@router.get('/financial-report')
async def admin_financial_report(
    tenant_id: str | None = None,
    service_type: str | None = None,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """System finance view, scoped by partner and service module.

    It intentionally aggregates only the financial snapshots belonging to each
    module. Pending values remain accounts receivable; they are never counted
    as received revenue or as payable partner settlements.
    """
    _ensure_admin(current_user)
    allowed_types = {"parking", "vehicle_rental", "sports_field", "tourism_company", "convenience"}
    if service_type and service_type not in allowed_types:
        raise HTTPException(status_code=422, detail="Tipo de serviço inválido")

    profiles = (await db.scalars(select(PartnerProfile).where(
        PartnerProfile.approval_status == "approved",
    ))).all()
    if tenant_id:
        profiles = [profile for profile in profiles if profile.tenant_id == tenant_id]
    profile_by_tenant = {profile.tenant_id: profile for profile in profiles}
    eligible_tenants = set(profile_by_tenant)
    global_fee_rows = (await db.scalars(select(PlatformFee).where(
        PlatformFee.service_type.in_(("reservation_customer", "reservation_partner")),
        PlatformFee.is_active.is_(True),
    ))).all()
    global_fee_percent = {row.service_type: float(row.percentage or 0) for row in global_fee_rows}
    service_tenants = {
        "parking": set((await db.scalars(select(Parking.tenant_id).where(
            Parking.tenant_id.in_(eligible_tenants),
        ))).all()),
        "vehicle_rental": set((await db.scalars(select(RentalCompany.tenant_id).where(
            RentalCompany.tenant_id.in_(eligible_tenants),
        ))).all()),
        "sports_field": set((await db.scalars(select(SportsField.tenant_id).where(
            SportsField.tenant_id.in_(eligible_tenants),
        ))).all()),
        "tourism_company": set((await db.scalars(select(TourismReservation.tenant_id).where(
            TourismReservation.tenant_id.in_(eligible_tenants),
        ))).all()),
        "convenience": set((await db.scalars(select(ParkingConvenienceSale.tenant_id).where(
            ParkingConvenienceSale.tenant_id.in_(eligible_tenants),
        ))).all()),
    }
    # A tourism unit with no sale yet must still appear in the administrative
    # financial filter, otherwise a new agency looks like it was not created.
    from app.modules.tourism.models import TourismUnit
    service_tenants["tourism_company"].update((await db.scalars(select(TourismUnit.tenant_id).where(
        TourismUnit.tenant_id.in_(eligible_tenants),
    ))).all())

    rows: list[dict] = []
    transactions: list[dict] = []
    tenant_users = (await db.scalars(select(User).where(User.tenant_id.in_(eligible_tenants)))).all() if eligible_tenants else []
    user_name_by_id = {
        user.id: (getattr(user, "full_name", None) or getattr(user, "name", None) or user.email)
        for user in tenant_users
    }

    def reservation_platform_total(row) -> float:
        """Return both canonical fee sides for an admin transaction.

        Older rows only persisted ``platform_fee_amount`` (customer side),
        while new snapshots contain customer and partner lines.
        """
        snapshot = getattr(row, "platform_fee_snapshot", None)
        if snapshot:
            try:
                return round(sum(float(item.get("fee_amount", 0)) for item in json.loads(snapshot)), 2)
            except (TypeError, ValueError, json.JSONDecodeError):
                pass
        return float(getattr(row, "platform_fee_amount", 0) or 0)

    def add_transaction(*, tenant_id: str, partner_name: str, service_type: str,
                        reservation_id: str, value: float, admin_fee: float = 0,
                        affiliate_fee: float = 0, guide_fee: float = 0,
                        status: str, payment_status: str, created_at=None,
                        reservation_number: str | None = None,
                        affiliate_name: str | None = None,
                        guide_name: str | None = None,
                        affiliate_code: str | None = None):
        received = payment_status == "paid" or status == "completed"
        transactions.append({
            "tenant_id": tenant_id,
            "partner_name": partner_name,
            "service_type": service_type,
            "reservation_id": reservation_id,
            "reservation_number": reservation_number or f"#{str(reservation_id)[:8].upper()}",
            "value": round(value, 2),
            "administrative_fee": round(admin_fee, 2),
            "affiliate_fee": round(affiliate_fee, 2),
            "guide_fee": round(guide_fee, 2),
            "affiliate_name": affiliate_name,
            "guide_name": guide_name,
            "affiliate_code": affiliate_code,
            "status": status,
            "payment_status": payment_status,
            "created_at": created_at.isoformat() if created_at else None,
            "payout_due_business_days": 5 if received and (affiliate_fee or guide_fee) else None,
        })

    for partner_tenant_id, profile in profile_by_tenant.items():
        partner_name = profile.company_name
        for active_service_type in allowed_types:
            if service_type and active_service_type != service_type:
                continue
            if partner_tenant_id not in service_tenants[active_service_type]:
                continue
            if active_service_type == "parking":
                reservations = (await db.scalars(
                    select(Reservation).join(Parking, Parking.id == Reservation.parking_id).where(
                        Parking.tenant_id == partner_tenant_id,
                    )
                )).all()
                paid = [row for row in reservations if row.payment_status in {"paid", "reservation_fee_paid"}]
                pending = [row for row in reservations if row.status not in {"cancelled", "expired"} and row.payment_status != "paid"]
                rows.append(_admin_financial_line(
                    tenant_id=partner_tenant_id, partner_name=partner_name, service_type="parking",
                    paid_amount=sum(float(row.final_total or row.estimated_total or 0) for row in paid),
                    pending_amount=sum(float(row.final_total or row.estimated_total or 0) for row in pending),
                    platform_fees=sum(reservation_platform_total(row) for row in paid),
                    operations_paid=len(paid), operations_pending=len(pending),
                ))
                for reservation in reservations:
                    add_transaction(
                        tenant_id=partner_tenant_id, partner_name=partner_name,
                        service_type="parking", reservation_id=reservation.id,
                        value=float(reservation.final_total or reservation.estimated_total or 0),
                        admin_fee=reservation_platform_total(reservation),
                        guide_fee=float(reservation.guide_commission_amount or 0),
                        status=str(reservation.status), payment_status=str(reservation.payment_status),
                        created_at=reservation.created_at,
                    )
            elif active_service_type == "vehicle_rental":
                reservations = (await db.scalars(
                    select(RentalReservation).join(RentalCompany, RentalCompany.id == RentalReservation.company_id).where(
                        RentalCompany.tenant_id == partner_tenant_id,
                    )
                )).all()
                paid = [row for row in reservations if row.payment_status == "paid"]
                pending = [row for row in reservations if row.status not in {"cancelled", "expired"} and row.payment_status != "paid"]
                rows.append(_admin_financial_line(
                    tenant_id=partner_tenant_id, partner_name=partner_name, service_type="vehicle_rental",
                    paid_amount=sum(float(row.payment_total_amount or row.final_total or row.total_price or 0) for row in paid),
                    pending_amount=sum(float(row.payment_total_amount or row.final_total or row.total_price or 0) for row in pending),
                    platform_fees=sum(float(row.platform_fee_amount or 0) for row in paid),
                    operations_paid=len(paid), operations_pending=len(pending),
                ))
                for reservation in reservations:
                    add_transaction(
                        tenant_id=partner_tenant_id, partner_name=partner_name,
                        service_type="vehicle_rental", reservation_id=reservation.id,
                        value=float(reservation.payment_total_amount or reservation.final_total or reservation.total_price or 0),
                        admin_fee=float(reservation.platform_fee_amount or 0),
                        affiliate_fee=float(reservation.affiliate_commission_amount or 0),
                        guide_fee=float(reservation.operator_commission_amount or 0),
                        status=str(reservation.status), payment_status=str(reservation.payment_status),
                        created_at=reservation.created_at,
                        reservation_number=getattr(reservation, "reservation_number", None),
                    )
            elif active_service_type == "sports_field":
                reservations = (await db.scalars(select(SportsFieldReservation).where(
                    SportsFieldReservation.tenant_id == partner_tenant_id,
                ))).all()
                paid = [row for row in reservations if row.payment_status == "paid"]
                pending = [row for row in reservations if row.status not in {"cancelled", "expired"} and row.payment_status != "paid"]
                rows.append(_admin_financial_line(
                    tenant_id=partner_tenant_id, partner_name=partner_name, service_type="sports_field",
                    paid_amount=sum(float(row.total_amount or 0) for row in paid),
                    pending_amount=sum(float(row.total_amount or 0) for row in pending),
                    platform_fees=0, operations_paid=len(paid), operations_pending=len(pending),
                ))
                for reservation in reservations:
                    add_transaction(
                        tenant_id=partner_tenant_id, partner_name=partner_name,
                        service_type="sports_field", reservation_id=reservation.id,
                        value=float(reservation.total_amount or 0),
                        status=str(reservation.status), payment_status=str(reservation.payment_status),
                        created_at=reservation.created_at,
                    )
            elif active_service_type == "tourism_company":
                reservations = (await db.scalars(select(TourismReservation).where(
                    TourismReservation.tenant_id == partner_tenant_id,
                ))).all()
                paid = [row for row in reservations if row.payment_status == "paid"]
                pending = [row for row in reservations if row.status not in {"cancelled", "expired"} and row.payment_status != "paid"]
                # Tourism stores commissions separately; a platform fee snapshot
                # will be added when its central payment provider is enabled.
                recognized_amount = sum(float(row.financial_received_amount or row.amount_paid or row.agreed_amount or 0) for row in paid)
                gross_paid = sum(float(row.agreed_amount or 0) for row in paid)
                customer_fee_paid = round(gross_paid * global_fee_percent.get("reservation_customer", 0) / 100, 2)
                partner_fee_paid = round(gross_paid * global_fee_percent.get("reservation_partner", 0) / 100, 2)
                rows.append(_admin_financial_line(
                    tenant_id=partner_tenant_id, partner_name=partner_name, service_type="tourism_company",
                    paid_amount=recognized_amount,
                    pending_amount=sum(max(0, float(row.agreed_amount or 0) - float(row.amount_paid or 0)) for row in pending),
                    platform_fees=customer_fee_paid + partner_fee_paid,
                    operations_paid=len(paid), operations_pending=len(pending),
                    partner_payable=sum(float(row.provider_payout_amount or 0) for row in paid),
                ) | {
                    "gross_sales": round(gross_paid, 2),
                    "agency_revenue": round(sum(float(row.agency_commission_amount or 0) for row in paid), 2),
                    "customer_fee_received": customer_fee_paid,
                    "partner_fee_received": partner_fee_paid,
                    "fee_breakdown": {
                        "customer_rate_percent": global_fee_percent.get("reservation_customer", 0),
                        "partner_rate_percent": global_fee_percent.get("reservation_partner", 0),
                        "customer_fee_received": customer_fee_paid,
                        "partner_fee_received": partner_fee_paid,
                    },
                })
                for reservation in reservations:
                    reservation_gross = float(reservation.agreed_amount or 0)
                    add_transaction(
                        tenant_id=partner_tenant_id, partner_name=partner_name,
                        service_type="tourism_company", reservation_id=reservation.id,
                        value=reservation_gross,
                        admin_fee=round(
                            reservation_gross
                            * (global_fee_percent.get("reservation_customer", 0)
                               + global_fee_percent.get("reservation_partner", 0))
                            / 100,
                            2,
                        ),
                        affiliate_fee=float(reservation.affiliate_commission_amount or 0),
                        guide_fee=float(reservation.operator_commission_amount or 0),
                        status=str(reservation.status), payment_status=str(reservation.payment_status),
                        created_at=reservation.created_at,
                        reservation_number=getattr(reservation, "reservation_number", None),
                        affiliate_name=reservation.affiliate_code,
                        guide_name=user_name_by_id.get(reservation.seller_id),
                        affiliate_code=reservation.affiliate_code,
                    )
            elif active_service_type == "convenience":
                sales = (await db.scalars(select(ParkingConvenienceSale).where(
                    ParkingConvenienceSale.tenant_id == partner_tenant_id,
                ))).all()
                completed = [row for row in sales if row.status == "completed"]
                pending = [row for row in sales if row.status not in {"completed", "cancelled"}]
                rows.append(_admin_financial_line(
                    tenant_id=partner_tenant_id, partner_name=partner_name, service_type="convenience",
                    paid_amount=sum(float(row.total_amount or 0) for row in completed),
                    pending_amount=sum(float(row.total_amount or 0) for row in pending),
                    platform_fees=0, operations_paid=len(completed), operations_pending=len(pending),
                ))
                for sale in sales:
                    add_transaction(
                        tenant_id=partner_tenant_id, partner_name=partner_name,
                        service_type="convenience", reservation_id=sale.id,
                        value=float(sale.total_amount or 0), status=sale.status,
                        payment_status="paid" if sale.status == "completed" else sale.status,
                        created_at=sale.created_at,
                    )

    summary = {
        "received": round(sum(row["received"] for row in rows), 2),
        "accounts_receivable": round(sum(row["accounts_receivable"] for row in rows), 2),
        "platform_fees_received": round(sum(row["platform_fees_received"] for row in rows), 2),
        "partner_payable": round(sum(row["partner_payable"] for row in rows), 2),
        "affiliate_guide_payable": round(
            sum(
                item["affiliate_fee"] + item["guide_fee"]
                for item in transactions
                if item["payment_status"] == "paid" or item["status"] == "completed"
            ),
            2,
        ),
    }
    paid_transactions = [
        item for item in transactions
        if item["payment_status"] == "paid" or item["status"] == "completed"
    ]
    # Keep the combined field for API compatibility, but expose independent
    # balances so the administrative dashboard can schedule each payout type.
    summary["affiliate_payable"] = round(
        sum(item["affiliate_fee"] for item in paid_transactions), 2
    )
    summary["guide_payable"] = round(
        sum(item["guide_fee"] for item in paid_transactions), 2
    )
    transactions.sort(key=lambda item: item.get("created_at") or "", reverse=True)
    return {
        "filters": {"tenant_id": tenant_id, "service_type": service_type},
        "summary": summary,
        "partners": rows,
        "transactions": transactions,
        "payout_policy": {
            "affiliate_and_guide_payout_business_days": 5,
            "description": "Valores de afiliados e guias ficam pendentes até a conciliação e devem ser repassados em até 5 dias úteis.",
        },
    }


@router.get('/partners')
async def list_admin_partners(db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    """Lista empresas parceiras com seus recursos para a gestão do sistema."""
    _ensure_admin(current_user)
    tenants = (await db.scalars(select(Tenant).order_by(Tenant.created_at.desc()))).all()
    profiles = (await db.scalars(select(PartnerProfile))).all()
    documents = (await db.scalars(select(PartnerDocument))).all()
    documents_by_tenant: dict[str, list[PartnerDocument]] = {}
    for document in documents:
        documents_by_tenant.setdefault(document.tenant_id, []).append(document)
    profile_by_tenant = {profile.tenant_id: profile for profile in profiles}
    result = []
    for tenant in tenants:
        profile = profile_by_tenant.get(tenant.id)
        users = (await db.scalars(select(User).where(User.tenant_id == tenant.id).order_by(User.created_at))).all()
        parkings = (await db.scalars(select(Parking).where(Parking.tenant_id == tenant.id).order_by(Parking.created_at))).all()
        tourism_units = (await db.scalars(select(TourismUnit).where(TourismUnit.tenant_id == tenant.id).order_by(TourismUnit.created_at))).all()
        operator_count = sum(1 for user in users if user.role == UserRoleEnum.OPERATOR)
        active_units = [parking for parking in parkings if parking.is_active]
        service_count_by_parking = {
            parking.id: int(count or 0)
            for parking, count in (await db.execute(
                select(Parking, func.count(ParkingService.id))
                .outerjoin(
                    ParkingService,
                    (ParkingService.parking_id == Parking.id)
                    & ParkingService.is_active.is_(True),
                )
                .where(Parking.tenant_id == tenant.id, Parking.is_active.is_(True))
                .group_by(Parking.id)
            )).all()
        }
        service_slots = sum(max(1, service_count_by_parking.get(parking.id, 0)) for parking in active_units)
        calculated_operator_limit = max(1, service_slots) * 2
        allowed_operators = tenant.operator_limit_override if tenant.operator_limit_override is not None else calculated_operator_limit
        extra = await db.scalar(select(func.coalesce(func.sum(OperatorPackageRequest.quantity), 0)).where(OperatorPackageRequest.tenant_id == tenant.id, OperatorPackageRequest.status == 'approved')) or 0
        parking_service_count = await db.scalar(select(func.count(ParkingService.id)).join(Parking, Parking.id == ParkingService.parking_id).where(Parking.tenant_id == tenant.id, ParkingService.is_active.is_(True))) or 0
        parking_services = (await db.execute(
            select(ParkingService, Parking.name)
            .join(Parking, Parking.id == ParkingService.parking_id)
            .where(Parking.tenant_id == tenant.id)
            .order_by(Parking.name, ParkingService.name)
        )).all()
        guide_ids = [user.id for user in users if user.role == UserRoleEnum.TOUR_GUIDE]
        guide_service_count = 0
        guide_services = []
        if guide_ids:
            guide_service_count = await db.scalar(select(func.count(GuideService.id)).where(GuideService.guide_user_id.in_(guide_ids), GuideService.is_active.is_(True))) or 0
            guide_services = (await db.scalars(
                select(GuideService).where(GuideService.guide_user_id.in_(guide_ids)).order_by(GuideService.name)
            )).all()
        service_rows = [
            {'id': service.id, 'service_type': 'parking', 'name': service.name,
             'code': service.code, 'price': service.price, 'is_active': service.is_active,
             'unit_name': parking_name}
            for service, parking_name in parking_services
        ] + [
            {'id': service.id, 'service_type': 'tour_guide', 'name': service.name,
             'code': None, 'price': service.price, 'is_active': service.is_active,
             'unit_name': None}
            for service in guide_services
        ]
        # Tourism units are first-class service units just like parking and
        # rental branches. Include them even before the first reservation so
        # the admin panel can manage a newly created agency.
        service_rows += [
            {'id': unit.id, 'service_type': 'tourism_company', 'name': unit.name,
             'code': None, 'price': None, 'is_active': unit.is_active,
             'unit_name': unit.name, 'parent_unit_id': unit.parent_unit_id,
             'unit_kind': unit.unit_kind, 'city': unit.city,
             'latitude': unit.latitude, 'longitude': unit.longitude}
            for unit in tourism_units
        ]
        result.append({
            'tenant_id': tenant.id,
            'company_name': profile.company_name if profile else tenant.name,
            'tenant_name': tenant.name,
            'tenant_status': tenant.status.value,
            'service_type': profile.service_type if profile else 'other',
            'approval_status': profile.approval_status if profile else 'profile_missing',
            'is_map_visible': profile.is_map_visible if profile else True,
            'documents': [
                {
                    'id': document.id,
                    'document_type': document.document_type,
                    'file_name': document.file_name,
                    'download_path': f'/admin/platform-fees/partners/{tenant.id}/documents/{document.id}',
                    'created_at': document.created_at.isoformat() + 'Z',
                }
                for document in documents_by_tenant.get(tenant.id, [])
            ],
            'users': [{'id': user.id, 'name': user.name, 'email': user.email, 'role': user.role.value, 'is_active': user.is_active} for user in users],
            'parkings': [{'id': parking.id, 'name': parking.name, 'address': parking.address,
                'city': parking.city, 'lat': parking.lat, 'lng': parking.lng,
                'is_active': parking.is_active, 'service_type': 'parking'} for parking in parkings],
            'tourism_units': [{'id': unit.id, 'name': unit.name, 'address': unit.address,
                'city': unit.city, 'latitude': unit.latitude, 'longitude': unit.longitude,
                'is_active': unit.is_active, 'service_type': 'tourism_company',
                'unit_kind': unit.unit_kind, 'parent_unit_id': unit.parent_unit_id}
                for unit in tourism_units],
            'services': service_rows,
            'services_count': parking_service_count + guide_service_count + len(tourism_units),
            'operator_count': operator_count,
            'operator_limit': int(allowed_operators) + int(extra),
            'base_operator_limit': int(allowed_operators),
            'approved_extra_operators': int(extra),
            'operator_limit_override': tenant.operator_limit_override,
            'global_service_fee_count': await db.scalar(select(func.count(PlatformFee.id)).where(PlatformFee.is_active.is_(True))) or 0,
        })
    return result


@router.patch('/partners/{tenant_id}/approval')
async def review_partner_approval(
    tenant_id: str,
    data: PartnerApprovalRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Analisa o parceiro em duas etapas: documentos e vistoria do local."""
    _ensure_admin(current_user)
    profile = await db.scalar(select(PartnerProfile).where(PartnerProfile.tenant_id == tenant_id))
    tenant = await db.get(Tenant, tenant_id)
    if profile is None or tenant is None:
        raise HTTPException(status_code=404, detail='Parceiro não encontrado')

    previous = profile.approval_status
    if data.decision == 'reject':
        profile.approval_status = 'rejected'
        tenant.status = TenantStatusEnum.SUSPENDED
    elif data.stage == 'documents':
        profile.approval_status = 'waiting_inspection'
    else:
        profile.approval_status = 'approved'
        tenant.status = TenantStatusEnum.ACTIVE

    _audit(
        db,
        current_user,
        f'partner.approval.{data.stage}.{data.decision}',
        'partner_profile',
        profile.id,
        tenant_id,
        {'before': previous, 'after': profile.approval_status},
    )
    await db.commit()
    return {
        'tenant_id': tenant_id,
        'approval_status': profile.approval_status,
        'tenant_status': tenant.status.value,
    }


@router.get('/partners/{tenant_id}/documents/{document_id}')
async def download_partner_document(
    tenant_id: str,
    document_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_admin(current_user)
    document = await db.scalar(
        select(PartnerDocument).where(
            PartnerDocument.id == document_id,
            PartnerDocument.tenant_id == tenant_id,
        )
    )
    if document is None:
        raise HTTPException(status_code=404, detail='Documento não encontrado')
    path = Path(document.storage_path).resolve()
    root = Path('/app/storage/partner_documents').resolve()
    if root not in path.parents or not path.is_file():
        raise HTTPException(status_code=404, detail='Documento não encontrado')
    return FileResponse(path, filename=document.file_name)


@router.get('/partners/{tenant_id}/fees')
async def list_partner_fee_overrides(tenant_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _ensure_admin(current_user)
    if await db.get(Tenant, tenant_id) is None:
        raise HTTPException(status_code=404, detail='Parceiro não encontrado')
    globals_ = (await db.scalars(select(PlatformFee).order_by(PlatformFee.service_type))).all()
    overrides = (await db.scalars(select(PartnerPlatformFee).where(PartnerPlatformFee.tenant_id == tenant_id))).all()
    override_by_type = {item.service_type: item for item in overrides}
    rows = [{**_fee_payload(global_fee), 'source': 'partner' if global_fee.service_type in override_by_type else 'global', 'tenant_id': tenant_id, **({
        'fee_mode': override_by_type[global_fee.service_type].fee_mode,
        'fixed_amount': override_by_type[global_fee.service_type].fixed_amount,
        'percentage': override_by_type[global_fee.service_type].percentage,
        'min_fee': override_by_type[global_fee.service_type].min_fee,
        'max_fee': override_by_type[global_fee.service_type].max_fee,
        'is_active': override_by_type[global_fee.service_type].is_active,
    } if global_fee.service_type in override_by_type else {})} for global_fee in globals_]
    global_types = {item.service_type for item in globals_}
    rows.extend({**_fee_payload(item), 'source': 'partner', 'tenant_id': tenant_id} for item in overrides if item.service_type not in global_types)
    return rows


@router.put('/partners/{tenant_id}/fees/{service_type}')
async def set_partner_fee_override(tenant_id: str, service_type: str, data: PlatformFeeRequest, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _ensure_admin(current_user)
    if await db.get(Tenant, tenant_id) is None:
        raise HTTPException(status_code=404, detail='Parceiro não encontrado')
    item = await db.scalar(select(PartnerPlatformFee).where(PartnerPlatformFee.tenant_id == tenant_id, PartnerPlatformFee.service_type == service_type))
    if item is None:
        item = PartnerPlatformFee(tenant_id=tenant_id, service_type=service_type)
        db.add(item)
    item.fee_mode = data.fee_mode
    item.fixed_amount = data.fixed_amount
    item.percentage = data.percentage
    item.min_fee = data.min_fee
    item.max_fee = data.max_fee
    item.is_active = data.is_active
    _audit(db, current_user, 'partner.fee.updated', 'partner_fee', item.id or tenant_id, tenant_id, data.model_dump())
    await db.commit()
    return {'tenant_id': tenant_id, 'service_type': service_type, 'source': 'partner', **_fee_payload(item)}


@router.get('/partners/{tenant_id}/units/{parking_id}')
async def get_partner_unit(tenant_id: str, parking_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _ensure_admin(current_user)
    unit = await db.scalar(select(Parking).where(Parking.id == parking_id, Parking.tenant_id == tenant_id))
    if unit is None:
        raise HTTPException(status_code=404, detail='Unidade não encontrada para este parceiro')
    return _unit_payload(unit)


@router.patch('/partners/{tenant_id}/units/{parking_id}')
async def update_partner_unit(tenant_id: str, parking_id: str, data: ParkingUnitUpdateRequest, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _ensure_admin(current_user)
    unit = await db.scalar(select(Parking).where(Parking.id == parking_id, Parking.tenant_id == tenant_id))
    if unit is None:
        raise HTTPException(status_code=404, detail='Unidade não encontrada para este parceiro')
    changes = data.model_dump(exclude_unset=True, exclude_none=True)
    if not changes:
        raise HTTPException(status_code=422, detail='Informe ao menos um campo da unidade')
    before = {key: getattr(unit, key) for key in changes}
    for key, value in changes.items():
        setattr(unit, key, value)
    _audit(db, current_user, 'partner.unit.updated', 'parking_unit', unit.id, tenant_id, {'before': before, 'after': changes})
    await db.commit()
    await db.refresh(unit)
    return _unit_payload(unit)


@router.get('/partners/{tenant_id}/units/{parking_id}/fees')
async def get_partner_unit_fees(tenant_id: str, parking_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _ensure_admin(current_user)
    unit = await db.scalar(select(Parking).where(Parking.id == parking_id, Parking.tenant_id == tenant_id))
    if unit is None:
        raise HTTPException(status_code=404, detail='Unidade não encontrada para este parceiro')
    global_rows = (await db.scalars(select(PlatformFee).order_by(PlatformFee.service_type))).all()
    partner_rows = (await db.scalars(select(PartnerPlatformFee).where(PartnerPlatformFee.tenant_id == tenant_id))).all()
    unit_rows = (await db.scalars(select(ParkingPlatformFee).where(ParkingPlatformFee.parking_id == parking_id))).all()
    partner_by_type = {fee.service_type: fee for fee in partner_rows}
    unit_by_type = {fee.service_type: fee for fee in unit_rows}
    rows = []
    seen = set()
    for global_fee in global_rows:
        service_type = global_fee.service_type
        effective = unit_by_type.get(service_type) or partner_by_type.get(service_type) or global_fee
        source = 'unit' if service_type in unit_by_type else 'partner' if service_type in partner_by_type else 'global'
        rows.append({**_fee_payload(effective), 'source': source, 'tenant_id': tenant_id, 'parking_id': parking_id})
        seen.add(service_type)
    for fee in unit_rows:
        if fee.service_type not in seen:
            rows.append({**_fee_payload(fee), 'source': 'unit', 'tenant_id': tenant_id, 'parking_id': parking_id})
            seen.add(fee.service_type)
    for fee in partner_rows:
        if fee.service_type not in seen:
            rows.append({**_fee_payload(fee), 'source': 'partner', 'tenant_id': tenant_id, 'parking_id': parking_id})
    return rows


@router.put('/partners/{tenant_id}/units/{parking_id}/fees/{service_type}')
async def set_partner_unit_fee(tenant_id: str, parking_id: str, service_type: str, data: PlatformFeeRequest, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _ensure_admin(current_user)
    unit = await db.scalar(select(Parking).where(Parking.id == parking_id, Parking.tenant_id == tenant_id))
    if unit is None:
        raise HTTPException(status_code=404, detail='Unidade não encontrada para este parceiro')
    item = await db.scalar(select(ParkingPlatformFee).where(
        ParkingPlatformFee.parking_id == parking_id,
        ParkingPlatformFee.service_type == service_type,
    ))
    if item is None:
        item = ParkingPlatformFee(tenant_id=tenant_id, parking_id=parking_id, service_type=service_type)
        db.add(item)
    before = _fee_payload(item) if item.id else None
    item.fee_mode = data.fee_mode
    item.fixed_amount = data.fixed_amount
    item.percentage = data.percentage
    item.min_fee = data.min_fee
    item.max_fee = data.max_fee
    item.is_active = data.is_active
    _audit(db, current_user, 'partner.unit_fee.updated', 'parking_unit_fee', item.id or parking_id, tenant_id,
           {'service_type': service_type, 'before': before, 'after': data.model_dump()})
    await db.commit()
    await db.refresh(item)
    return {'source': 'unit', 'tenant_id': tenant_id, 'parking_id': parking_id, **_fee_payload(item)}


def _unit_payload(unit: Parking) -> dict:
    return {
        'id': unit.id, 'tenant_id': unit.tenant_id, 'service_type': 'parking',
        'name': unit.name, 'address': unit.address, 'city': unit.city,
        'lat': unit.lat, 'lng': unit.lng, 'is_active': unit.is_active,
        'total_spots': unit.total_spots, 'available_spots': unit.available_spots,
    }


@router.get('/customers')
async def list_admin_customers(query: str | None = None, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _ensure_admin(current_user)
    # Admin keeps visibility of soft-deleted accounts so they can audit or
    # explicitly reactivate them; partner-facing user lists filter these out.
    statement = select(User).where(User.role == UserRoleEnum.CUSTOMER)
    if query:
        needle = f"%{query.strip()}%"
        statement = statement.where((User.name.ilike(needle)) | (User.email.ilike(needle)) | (User.phone.ilike(needle)))
    users = (await db.scalars(statement.order_by(User.created_at.desc()).limit(500))).all()
    return [{'id': user.id, 'name': user.name, 'email': user.email, 'phone': user.phone,
             'is_active': user.is_active, 'must_change_password': user.must_change_password,
             'temporary_password_expires_at': user.temporary_password_expires_at.isoformat() + 'Z' if user.temporary_password_expires_at else None,
             'created_at': user.created_at.isoformat() + 'Z'} for user in users]


@router.patch('/users/{user_id}/status')
async def set_admin_user_status(user_id: str, data: UserActiveRequest, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _ensure_admin(current_user)
    user = await db.get(User, user_id)
    if user is None or user.role == UserRoleEnum.SUPER_ADMIN:
        raise HTTPException(status_code=404, detail='Usuário não encontrado')
    if not data.is_active and not (data.reason and data.reason.strip()):
        raise HTTPException(status_code=422, detail='Informe o motivo da desativação')
    user.is_active = data.is_active
    user.deactivation_reason = None if data.is_active else data.reason.strip()
    user.deleted_at = None if data.is_active else datetime.utcnow()
    _audit(db, current_user, 'user.status.updated', 'user', user.id, user.tenant_id,
           {'is_active': user.is_active, 'reason': user.deactivation_reason})
    await db.commit()
    if not data.is_active:
        await EmailService.send_template(
            db, user.email, 'user_deactivation', 'pt_BR',
            {'name': user.name, 'reason': user.deactivation_reason or ''},
        )
    return {'id': user.id, 'is_active': user.is_active}


@router.post('/users/{user_id}/resend-activation')
async def resend_admin_activation(
    user_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Regenerate a first-access link from the platform admin console.

    The token is intentionally not persisted or returned by user-list
    endpoints. It is returned only for this explicit, audited admin action so
    homologation staff can copy it to the approved WhatsApp channel.
    """
    _ensure_admin(current_user)
    user = await db.scalar(select(User).where(User.id == user_id, User.deleted_at.is_(None)))
    if user is None:
        raise HTTPException(status_code=404, detail='Usuário não encontrado')
    if not user.email:
        raise HTTPException(status_code=422, detail='O usuário precisa de e-mail para ativação')
    if not user.is_active:
        raise HTTPException(status_code=409, detail='Ative o usuário antes de recriar o link')
    if not user.must_change_password:
        raise HTTPException(status_code=409, detail='Este usuário não possui ativação pendente')
    activation_token = create_first_access_token(user.id)
    activation_url = f"{settings.PUBLIC_APP_URL.rstrip('/')}?activate_token={quote(activation_token, safe='')}"
    delivered = EmailService.send_email(
        user.email,
        'Novo link de ativação do ServiceHub',
        f'<p>Olá, {html.escape(user.name)}.</p><p>Use este link para definir sua senha: '
        f'<a href="{html.escape(activation_url, quote=True)}">Ativar acesso</a></p>',
    )
    _audit(db, current_user, 'user.activation_link.regenerated', 'user', user.id, user.tenant_id, {'email_sent': bool(delivered)})
    await db.commit()
    return {'id': user.id, 'activation_url': activation_url, 'email_sent': bool(delivered), 'expires_in_hours': 48}


@router.patch('/partners/{tenant_id}/status')
async def set_partner_status(tenant_id: str, data: UserActiveRequest, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _ensure_admin(current_user)
    tenant = await db.get(Tenant, tenant_id)
    if tenant is None:
        raise HTTPException(status_code=404, detail='Parceiro não encontrado')
    if not data.is_active and not (data.reason and data.reason.strip()):
        raise HTTPException(status_code=422, detail='Informe o motivo da desativação')
    profile = await db.scalar(select(PartnerProfile).where(PartnerProfile.tenant_id == tenant_id))
    previous = tenant.status.value
    tenant.status = TenantStatusEnum.ACTIVE if data.is_active else TenantStatusEnum.SUSPENDED
    if profile is not None:
        profile.approval_status = 'approved' if data.is_active else 'suspended'
    _audit(db, current_user, 'partner.status.updated', 'partner', tenant.id, tenant.id,
           {'previous': previous, 'is_active': data.is_active, 'reason': data.reason})
    await db.commit()
    if not data.is_active:
        recipients = (await db.scalars(select(User).where(
            User.tenant_id == tenant_id, User.is_active.is_(True)
        ))).all()
        for recipient in recipients:
            await EmailService.send_template(
                db, recipient.email, 'partner_deactivation', 'pt_BR',
                {'name': recipient.name, 'company': tenant.name, 'reason': data.reason or ''},
            )
    return {'tenant_id': tenant.id, 'is_active': data.is_active, 'status': tenant.status.value}


@router.patch('/partners/{tenant_id}/map-visibility')
async def set_partner_map_visibility(
    tenant_id: str,
    data: PartnerMapVisibilityRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Hide/show a partner in public discovery without changing its status."""
    _ensure_admin(current_user)
    profile = await db.scalar(select(PartnerProfile).where(PartnerProfile.tenant_id == tenant_id))
    if profile is None:
        raise HTTPException(status_code=404, detail='Parceiro não encontrado')
    previous = profile.is_map_visible
    profile.is_map_visible = data.is_visible
    _audit(db, current_user, 'partner.map_visibility.updated', 'partner', tenant_id, tenant_id,
           {'before': previous, 'after': data.is_visible})
    await db.commit()
    return {'tenant_id': tenant_id, 'is_map_visible': profile.is_map_visible}


@router.put('/partners/{tenant_id}/operator-capacity')
async def set_partner_operator_capacity(tenant_id: str, data: OperatorCapacityRequest, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _ensure_admin(current_user)
    tenant = await db.get(Tenant, tenant_id)
    if tenant is None:
        raise HTTPException(status_code=404, detail='Parceiro não encontrado')
    previous = tenant.operator_limit_override
    tenant.operator_limit_override = data.operator_limit
    _audit(db, current_user, 'partner.operator_capacity.updated', 'partner', tenant.id, tenant.id,
           {'previous_override': previous, 'operator_limit_override': data.operator_limit})
    await db.commit()
    return {'tenant_id': tenant.id, 'operator_limit': data.operator_limit, 'source': 'admin_override'}


@router.get('/partners/{tenant_id}/features')
async def get_partner_features(tenant_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _ensure_admin(current_user)
    if await db.get(Tenant, tenant_id) is None:
        raise HTTPException(status_code=404, detail='Parceiro não encontrado')
    profile = await db.scalar(select(PartnerProfile).where(PartnerProfile.tenant_id == tenant_id))
    catalog = features_for_service_type(profile.service_type if profile else None)
    rows = (await db.scalars(select(PartnerFeatureEntitlement).where(
        PartnerFeatureEntitlement.tenant_id == tenant_id
    ))).all()
    by_key = {row.feature_key: row for row in rows}
    return [{
        **feature,
        'service_types': list(feature['service_types']),
        'tenant_id': tenant_id,
        'is_enabled': by_key[feature['key']].is_enabled if feature['key'] in by_key else feature['default_is_enabled'],
        'is_paid': by_key[feature['key']].is_paid if feature['key'] in by_key else feature['default_is_paid'],
        'price': by_key[feature['key']].price if feature['key'] in by_key else feature.get('default_monthly_price', 0),
        'billing_period': by_key[feature['key']].billing_period if feature['key'] in by_key else feature['default_billing_period'],
        'billing_prices': _feature_prices(by_key[feature['key']]) if feature['key'] in by_key else ({'monthly': feature['default_monthly_price']} if feature.get('default_monthly_price') else {}),
        'payment_terms': _feature_payment_terms(by_key.get(feature['key'])),
        'expires_at': by_key[feature['key']].expires_at.isoformat() + 'Z' if feature['key'] in by_key and by_key[feature['key']].expires_at else None,
        'notes': by_key[feature['key']].notes if feature['key'] in by_key else None,
        'requestable': feature['requestable'],
        'quantity_based': feature.get('quantity_based', False),
    } for feature in catalog]


@router.put('/partners/{tenant_id}/features/{feature_key}')
async def set_partner_feature(tenant_id: str, feature_key: str, data: PartnerFeatureRequest, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _ensure_admin(current_user)
    if await db.get(Tenant, tenant_id) is None:
        raise HTTPException(status_code=404, detail='Parceiro não encontrado')
    profile = await db.scalar(select(PartnerProfile).where(PartnerProfile.tenant_id == tenant_id))
    catalog = features_for_service_type(profile.service_type if profile else None)
    if feature_key not in {feature['key'] for feature in catalog}:
        raise HTTPException(status_code=404, detail='Funcionalidade não cadastrada')
    if data.is_paid and data.price <= 0:
        raise HTTPException(status_code=422, detail='Informe um preço maior que zero para uma funcionalidade paga')
    if data.billing_period not in {'monthly', 'annual'}:
        raise HTTPException(status_code=422, detail='Periodicidade inválida')
    # Older web bundles sent the removed one-time field. Keep the endpoint
    # backward compatible while storing only the two supported plans.
    billing_prices = dict(data.billing_prices)
    if 'one_time' in billing_prices and 'monthly' not in billing_prices:
        billing_prices['monthly'] = billing_prices['one_time']
    billing_prices.pop('one_time', None)
    if set(billing_prices) - {'monthly', 'annual'}:
        raise HTTPException(status_code=422, detail='Modalidade de cobrança inválida')
    if any(value < 0 for value in billing_prices.values()):
        raise HTTPException(status_code=422, detail='Os valores não podem ser negativos')
    payment_terms = _normalise_payment_terms(data.payment_terms)
    item = await db.scalar(select(PartnerFeatureEntitlement).where(
        PartnerFeatureEntitlement.tenant_id == tenant_id,
        PartnerFeatureEntitlement.feature_key == feature_key,
    ))
    if item is None:
        item = PartnerFeatureEntitlement(tenant_id=tenant_id, feature_key=feature_key)
        db.add(item)
    before = {'is_enabled': item.is_enabled, 'is_paid': item.is_paid, 'price': item.price} if item.id else None
    item.is_enabled = data.is_enabled
    if data.is_enabled:
        item.expires_at = None
    item.is_paid = data.is_paid
    item.price = data.price
    item.billing_period = data.billing_period
    item.billing_prices = json.dumps(
        billing_prices or {data.billing_period: data.price}
    )
    item.payment_terms = json.dumps(payment_terms)
    item.notes = data.notes
    _audit(db, current_user, 'partner.feature.updated', 'partner_feature', item.id or tenant_id,
           tenant_id, {'feature_key': feature_key, 'before': before, 'after': data.model_dump()})
    await db.commit()
    await db.refresh(item)
    return {'tenant_id': tenant_id, 'feature_key': feature_key, 'is_enabled': item.is_enabled,
            'is_paid': item.is_paid, 'price': item.price, 'billing_period': item.billing_period,
            'billing_prices': _feature_prices(item),
            'payment_terms': payment_terms,
            'notes': item.notes}


def _feature_prices(item: PartnerFeatureEntitlement) -> dict[str, float]:
    try:
        values = json.loads(item.billing_prices or '{}')
    except json.JSONDecodeError:
        values = {}
    if 'monthly' not in values and 'one_time' in values:
        values['monthly'] = values['one_time']
    if not values and item.price > 0:
        values[item.billing_period] = item.price
    return {key: float(value) for key, value in values.items() if key in {'monthly', 'annual'}}


def _feature_payment_terms(item: PartnerFeatureEntitlement | None) -> dict:
    try:
        value = json.loads(item.payment_terms or '{}') if item else {}
    except json.JSONDecodeError:
        value = {}
    return _normalise_payment_terms(value)


@router.get('/feature-requests')
async def list_partner_feature_requests(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_admin(current_user)
    rows = (await db.execute(
        select(PartnerFeatureRequestModel, Tenant, User, PartnerProfile)
        .join(Tenant, Tenant.id == PartnerFeatureRequestModel.tenant_id)
        .join(User, User.id == PartnerFeatureRequestModel.requested_by)
        .outerjoin(PartnerProfile, PartnerProfile.tenant_id == Tenant.id)
        .order_by(PartnerFeatureRequestModel.created_at.desc())
    )).all()
    return [
        {
            'id': request.id,
            'tenant_id': request.tenant_id,
            'tenant_name': tenant.name,
            'service_type': profile.service_type if profile else None,
            'requested_by': user.email,
            'feature_key': request.feature_key,
            'feature_name': (feature_by_key(profile.service_type if profile else None, request.feature_key) or {}).get('name', request.feature_key),
            'quantity': request.quantity,
            'unit_price': request.unit_price,
            'total_price': request.total_price,
            'billing_period': request.billing_period,
            'payment_method': request.payment_method,
            'has_receipt': bool(request.receipt_path),
            'status': request.status,
            'notes': request.notes,
            'created_at': request.created_at.isoformat() + 'Z',
        }
        for request, tenant, user, profile in rows
    ]


@router.put('/feature-requests/{request_id}/{decision}')
async def review_partner_feature_request(
    request_id: str,
    decision: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_admin(current_user)
    if decision not in {'approve', 'reject'}:
        raise HTTPException(status_code=422, detail='Decisão inválida')
    request = await db.get(PartnerFeatureRequestModel, request_id)
    if request is None:
        raise HTTPException(status_code=404, detail='Solicitação não encontrada')
    if request.status != 'pending_review':
        raise HTTPException(status_code=409, detail='Solicitação já analisada')
    if not request.receipt_path:
        raise HTTPException(status_code=409, detail='Anexe um comprovante para que a gestão revise o pagamento')
    tenant = await db.get(Tenant, request.tenant_id)
    profile = await db.scalar(select(PartnerProfile).where(
        PartnerProfile.tenant_id == request.tenant_id
    ))
    feature = feature_by_key(profile.service_type if profile else None, request.feature_key)
    if feature is None:
        raise HTTPException(status_code=409, detail='Funcionalidade incompatível com o parceiro')

    if decision == 'approve':
        if request.feature_key in {'additional_units', 'additional_services'}:
            if request.feature_key == 'additional_units':
                current_capacity = int(await db.scalar(select(func.count(Parking.id)).where(
                    Parking.tenant_id == request.tenant_id
                )) or 0)
            elif profile and profile.service_type == 'parking':
                current_capacity = int(await db.scalar(
                    select(func.count(ParkingService.id))
                    .join(Parking, Parking.id == ParkingService.parking_id)
                    .where(Parking.tenant_id == request.tenant_id)
                ) or 0)
            else:
                guide_ids = select(User.id).where(User.tenant_id == request.tenant_id)
                current_capacity = int(await db.scalar(
                    select(func.count(GuideService.id)).where(GuideService.guide_user_id.in_(guide_ids))
                ) or 0)
            request.capacity_after = current_capacity + request.quantity
        else:
            entitlement = await db.scalar(select(PartnerFeatureEntitlement).where(
                PartnerFeatureEntitlement.tenant_id == request.tenant_id,
                PartnerFeatureEntitlement.feature_key == request.feature_key,
            ))
            if entitlement is None:
                entitlement = PartnerFeatureEntitlement(
                    tenant_id=request.tenant_id,
                    feature_key=request.feature_key,
                )
                db.add(entitlement)
            entitlement.is_enabled = True
            period_days = {'monthly': 30, 'annual': 365}[request.billing_period]
            entitlement.expires_at = datetime.utcnow() + timedelta(days=period_days)
        request.status = 'approved'
    else:
        request.status = 'rejected'
    request.reviewed_by = current_user.id
    request.reviewed_at = datetime.utcnow()
    _audit(
        db,
        current_user,
        f'partner.feature_request.{request.status}',
        'partner_feature_request',
        request.id,
        request.tenant_id,
        {
            'feature_key': request.feature_key,
            'quantity': request.quantity,
            'total_price': request.total_price,
        },
    )
    await db.commit()
    return {
        'id': request.id,
        'tenant_id': request.tenant_id,
        'feature_key': request.feature_key,
        'status': request.status,
        'enabled': decision == 'approve',
    }


@router.get('/feature-requests/{request_id}/receipt')
async def download_feature_request_receipt(
    request_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_admin(current_user)
    request = await db.get(PartnerFeatureRequestModel, request_id)
    if request is None or not request.receipt_path:
        raise HTTPException(status_code=404, detail='Comprovante não encontrado')
    path = Path(request.receipt_path).resolve()
    root = Path('/app/storage/feature_requests').resolve()
    if root not in path.parents or not path.is_file():
        raise HTTPException(status_code=404, detail='Comprovante não encontrado')
    return FileResponse(path, filename=path.name)


DEFAULT_SYSTEM_EMAIL_TEMPLATES = [
    {
        "template_key": "reservation_confirmation",
        "locale": "pt_BR",
        "display_name": "Confirmação de Reserva",
        "subject": "Sua reserva no ServiceHub foi confirmada! [#{{reservation_id}}]",
        "header_html": '<div style="background:#0F172A;padding:24px;text-align:center;color:#FFFFFF;"><h1 style="margin:0;font-size:22px;letter-spacing:1px;">ServiceHub</h1><p style="margin:4px 0 0;font-size:13px;color:#94A3B8;">Seu hub de serviços</p></div>',
        "body_html": '<div style="padding:24px;font-family:sans-serif;color:#334155;line-height:1.6;"><h2 style="color:#0F172A;">Olá, {{customer_name}}!</h2><p>Sua vaga está garantida na unidade <strong>{{parking_name}}</strong>.</p><table style="width:100%;border-collapse:collapse;margin:18px 0;background:#F8FAFC;border-radius:8px;padding:12px;"><tr><td style="padding:8px;font-weight:bold;">Placa do Veículo:</td><td style="padding:8px;">{{vehicle_plate}}</td></tr><tr><td style="padding:8px;font-weight:bold;">Previsão de Chegada:</td><td style="padding:8px;">{{arrival_time}}</td></tr><tr><td style="padding:8px;font-weight:bold;">Tipo de Vaga:</td><td style="padding:8px;">{{spot_type}}</td></tr><tr><td style="padding:8px;font-weight:bold;">Total:</td><td style="padding:8px;color:#16A34A;font-weight:bold;">R$ {{total_amount}}</td></tr></table><p>Apresente este comprovante ou o app na portaria para entrada expressa.</p></div>',
        "footer_html": '<div style="background:#F1F5F9;padding:16px;text-align:center;font-size:12px;color:#64748B;"><p style="margin:0;">ServiceHub · Rigaud Tech</p><p style="margin:4px 0 0;">Dúvidas? Entre em contato pelo app ou com nosso suporte.</p></div>',
    },
    {
        "template_key": "reservation_confirmation",
        "locale": "en",
        "display_name": "Reservation Confirmation",
        "subject": "Your ServiceHub booking is confirmed! [#{{reservation_id}}]",
        "header_html": '<div style="background:#0F172A;padding:24px;text-align:center;color:#FFFFFF;"><h1 style="margin:0;font-size:22px;letter-spacing:1px;">ServiceHub</h1><p style="margin:4px 0 0;font-size:13px;color:#94A3B8;">Your service hub</p></div>',
        "body_html": '<div style="padding:24px;font-family:sans-serif;color:#334155;line-height:1.6;"><h2 style="color:#0F172A;">Hello, {{customer_name}}!</h2><p>Your spot is reserved at <strong>{{parking_name}}</strong>.</p><table style="width:100%;border-collapse:collapse;margin:18px 0;background:#F8FAFC;border-radius:8px;padding:12px;"><tr><td style="padding:8px;font-weight:bold;">License Plate:</td><td style="padding:8px;">{{vehicle_plate}}</td></tr><tr><td style="padding:8px;font-weight:bold;">Estimated Arrival:</td><td style="padding:8px;">{{arrival_time}}</td></tr><tr><td style="padding:8px;font-weight:bold;">Total:</td><td style="padding:8px;color:#16A34A;font-weight:bold;">R$ {{total_amount}}</td></tr></table></div>',
        "footer_html": '<div style="background:#F1F5F9;padding:16px;text-align:center;font-size:12px;color:#64748B;"><p style="margin:0;">ServiceHub · Need help? Contact customer support.</p></div>',
    },
    {
        "template_key": "reservation_cancellation",
        "locale": "pt_BR",
        "display_name": "Cancelamento de Reserva",
        "subject": "Confirmação de Cancelamento de Reserva [#{{reservation_id}}]",
        "header_html": '<div style="background:#0F172A;padding:24px;text-align:center;color:#FFFFFF;"><h1 style="margin:0;font-size:22px;">ServiceHub</h1></div>',
        "body_html": '<div style="padding:24px;font-family:sans-serif;color:#334155;line-height:1.6;"><h2>Olá, {{customer_name}}</h2><p>Confirmamos o cancelamento da sua reserva no <strong>{{parking_name}}</strong>.</p><p>Motivo: {{cancel_reason}}</p><p>Caso tenha havido cobrança com direito a estorno, o valor de R$ {{refund_amount}} será creditado na sua forma de pagamento original conforme os termos da contratação.</p></div>',
        "footer_html": '<div style="background:#F1F5F9;padding:16px;text-align:center;font-size:12px;color:#64748B;"><p style="margin:0;">ServiceHub · Rigaud Tech</p></div>',
    },
    {
        "template_key": "checkout_receipt_pdf",
        "locale": "pt_BR",
        "display_name": "Recibo e Comprovante de Saída (PDF / Impressão)",
        "subject": "Comprovante de Saída e Estadia ServiceHub",
        "header_html": '<div style="text-align:center;border-bottom:2px dashed #000;padding-bottom:10px;"><h2 style="margin:0;">SERVICEHUB</h2><p style="margin:2px 0;font-size:12px;">Comprovante de Permanência e Recibo</p><p style="margin:2px 0;font-size:11px;">Unidade: {{parking_name}}</p></div>',
        "body_html": '<div style="font-family:monospace;font-size:12px;padding:10px 0;"><p>RES: #{{reservation_id}}</p><p>PLACA: {{vehicle_plate}}</p><p>ENTRADA: {{checkin_time}}</p><p>SAÍDA:   {{checkout_time}}</p><p>TEMPO TOTAL: {{duration_formatted}}</p><hr style="border:none;border-top:1px dashed #000;margin:8px 0;"/><table style="width:100%;font-size:12px;"><tr><td>Subtotal Vaga:</td><td style="text-align:right;">R$ {{base_amount}}</td></tr><tr><td>Serviços Extras:</td><td style="text-align:right;">R$ {{services_amount}}</td></tr><tr><td>Excesso de Horas:</td><td style="text-align:right;">R$ {{excess_amount}}</td></tr><tr style="font-weight:bold;font-size:14px;"><td>TOTAL PAGO:</td><td style="text-align:right;">R$ {{total_paid}}</td></tr></table><p style="margin-top:8px;">Forma de Pagamento: {{payment_method}}</p></div>',
        "footer_html": '<div style="text-align:center;border-top:2px dashed #000;padding-top:8px;font-size:10px;font-family:monospace;"><p style="margin:2px 0;">DOCUMENTO NÃO FISCAL</p><p style="margin:2px 0;">Obrigado pela preferência e boa viagem!</p><p style="margin:2px 0;">www.parkhere.app</p></div>',
    },
    {
        "template_key": "convenience_receipt_pdf",
        "locale": "pt_BR",
        "display_name": "Cupom de Venda de Conveniência (PDF / Impressão)",
        "subject": "Recibo de Compra na Loja de Conveniência",
        "header_html": '<div style="text-align:center;border-bottom:2px dashed #000;padding-bottom:10px;"><h2 style="margin:0;">SERVICEHUB CONVENIÊNCIA</h2><p style="margin:2px 0;font-size:12px;">{{parking_name}}</p></div>',
        "body_html": '<div style="font-family:monospace;font-size:12px;padding:10px 0;"><p>CUPOM: #{{sale_id}}</p><p>DATA: {{issued_at}}</p><p>CPF CLIENTE: {{customer_cpf}}</p><hr style="border:none;border-top:1px dashed #000;margin:8px 0;"/><table style="width:100%;font-size:12px;"><thead><tr><th style="text-align:left;">Item</th><th style="text-align:center;">Qtd</th><th style="text-align:right;">Total</th></tr></thead><tbody>{{items_rows}}</tbody></table><hr style="border:none;border-top:1px dashed #000;margin:8px 0;"/><table style="width:100%;font-size:12px;"><tr><td>Subtotal:</td><td style="text-align:right;">R$ {{subtotal}}</td></tr><tr><td>Desconto:</td><td style="text-align:right;">- R$ {{discount_total}}</td></tr><tr style="font-weight:bold;font-size:14px;"><td>TOTAL:</td><td style="text-align:right;">R$ {{total_amount}}</td></tr><tr><td>Pagamento:</td><td style="text-align:right;">{{payment_method}}</td></tr><tr><td>Troco:</td><td style="text-align:right;">R$ {{change_amount}}</td></tr></table></div>',
        "footer_html": '<div style="text-align:center;border-top:2px dashed #000;padding-top:8px;font-size:10px;font-family:monospace;"><p style="margin:2px 0;">CUPOM NÃO FISCAL</p><p style="margin:2px 0;">ServiceHub - Volte Sempre!</p></div>',
    },
]


@router.get('/email-templates')
async def list_email_templates(db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _ensure_admin(current_user)
    rows = (await db.scalars(select(EmailTemplate).order_by(EmailTemplate.template_key, EmailTemplate.locale))).all()
    if not rows:
        for tpl in DEFAULT_SYSTEM_EMAIL_TEMPLATES:
            new_row = EmailTemplate(**tpl)
            db.add(new_row)
        await db.commit()
        rows = (await db.scalars(select(EmailTemplate).order_by(EmailTemplate.template_key, EmailTemplate.locale))).all()
    return [_email_template_payload(row) for row in rows]


@router.put('/email-templates/{template_key}/{locale}')
async def update_email_template(template_key: str, locale: str, data: EmailTemplateRequest, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _ensure_admin(current_user)
    if locale not in {'pt_BR', 'en'}:
        raise HTTPException(status_code=422, detail='Idioma não suportado')
    row = await db.scalar(select(EmailTemplate).where(
        EmailTemplate.template_key == template_key, EmailTemplate.locale == locale
    ))
    if row is None:
        raise HTTPException(status_code=404, detail='Modelo de e-mail não encontrado')
    before = _email_template_payload(row)
    for key, value in data.model_dump().items():
        setattr(row, key, value)
    _audit(db, current_user, 'email_template.updated', 'email_template', row.id, None,
           {'before': before, 'after': data.model_dump()})
    await db.commit()
    await db.refresh(row)
    return _email_template_payload(row)


@router.get('/audit-logs')
async def list_admin_audit_logs(limit: int = 100, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _ensure_admin(current_user)
    rows = (await db.scalars(select(AdminAuditLog).order_by(AdminAuditLog.created_at.desc()).limit(max(1, min(limit, 500))))).all()
    return [{
        'id': row.id, 'actor_id': row.actor_id, 'tenant_id': row.tenant_id,
        'action': row.action, 'target_type': row.target_type, 'target_id': row.target_id,
        'details': json.loads(row.details) if row.details else {},
        'created_at': row.created_at.isoformat() + 'Z',
    } for row in rows]


def _email_template_payload(row: EmailTemplate) -> dict:
    return {
        'id': row.id, 'template_key': row.template_key, 'locale': row.locale,
        'display_name': row.display_name, 'subject': row.subject,
        'header_html': row.header_html, 'body_html': row.body_html,
        'footer_html': row.footer_html, 'is_active': row.is_active,
    }


@router.patch('/partners/{tenant_id}/services/{service_type}/{service_id}/status')
async def set_partner_service_status(
    tenant_id: str,
    service_type: str,
    service_id: str,
    data: UserActiveRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_admin(current_user)
    if service_type == 'parking':
        service = await db.scalar(
            select(ParkingService)
            .join(Parking, Parking.id == ParkingService.parking_id)
            .where(Parking.tenant_id == tenant_id, ParkingService.id == service_id)
        )
    elif service_type == 'tour_guide':
        service = await db.scalar(
            select(GuideService)
            .join(User, User.id == GuideService.guide_user_id)
            .where(User.tenant_id == tenant_id, GuideService.id == service_id)
        )
    else:
        raise HTTPException(status_code=422, detail='Tipo de serviço inválido')
    if service is None:
        raise HTTPException(status_code=404, detail='Serviço não encontrado')
    previous = service.is_active
    service.is_active = data.is_active
    _audit(db, current_user, 'partner.service.status.updated', 'partner_service',
           service.id, tenant_id, {'service_type': service_type, 'before': previous,
                                   'after': data.is_active})
    await db.commit()
    return {'id': service.id, 'service_type': service_type, 'is_active': service.is_active}


@router.put('/{service_type}')
async def upsert_platform_fee(
    service_type: str,
    data: PlatformFeeRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_admin(current_user)
    row = await db.scalar(select(PlatformFee).where(PlatformFee.service_type == service_type))
    before = _fee_payload(row) if row is not None else None
    if row is None:
        row = PlatformFee(service_type=service_type)
        db.add(row)
    row.fee_mode = data.fee_mode
    row.fixed_amount = data.fixed_amount
    row.percentage = data.percentage
    row.min_fee = data.min_fee
    row.max_fee = data.max_fee
    row.is_active = data.is_active
    _audit(db, current_user, 'platform_fee.updated', 'platform_fee', service_type,
           None, {'before': before, 'after': data.model_dump()})
    await db.commit()
    await db.refresh(row)
    return _fee_payload(row)


def _fee_payload(row: PlatformFee) -> dict:
    labels = {
        'reservation': ('Reservas', 'Reservations'),
        'payment': ('Pagamentos', 'Payments'),
        'parking': ('Reservas de estacionamento', 'Parking reservations'),
        'reservation_customer': ('Taxa de reserva do cliente', 'Customer reservation fee'),
        'reservation_partner': ('Taxa de reserva do parceiro', 'Partner reservation fee'),
        'vehicle_rental_customer': ('Taxa de locação — cliente', 'Rental fee — customer'),
        'vehicle_rental_partner': ('Taxa de locação — parceiro', 'Rental fee — partner'),
        'tourism_customer': ('Taxa de turismo — cliente', 'Tourism fee — customer'),
        'tourism_partner': ('Taxa de turismo — parceiro', 'Tourism fee — partner'),
        'car_wash': ('Serviços de lava-jato', 'Car wash services'),
        'insurance': ('Seguro', 'Insurance'),
        'transport': ('Transporte', 'Transport'),
        'tour_guide': ('Serviços de guia turístico', 'Tour guide services'),
        'guide_commission': ('Comissão de guia', 'Guide commission'),
        'cancellation': ('Cancelamento', 'Cancellation'),
        'establishment': ('Taxa do estabelecimento', 'Establishment fee'),
        'feature': ('Funcionalidades', 'Features'),
        'additional_units': ('Filiais adicionais', 'Additional branches'),
        'additional_services': ('Serviços extras do estacionamento', 'Extra parking services'),
        'financial_management': ('Financeiro Pro', 'Finance Pro'),
        'convenience_management': ('Módulo de conveniência', 'Convenience module'),
    }
    name, name_en = labels.get(row.service_type, (row.service_type, row.service_type))
    return {
        'service_type': row.service_type,
        'service_name': name,
        'service_name_en': name_en,
        'description': f'Taxa aplicada ao serviço {name}.',
        'description_en': f'Fee applied to the {name_en} service.',
        'fee_mode': row.fee_mode,
        'fixed_amount': row.fixed_amount,
        'percentage': row.percentage,
        'min_fee': row.min_fee,
        'max_fee': row.max_fee,
        'is_active': row.is_active,
    }


@router.get('/operator-packages/requests')
async def list_operator_package_requests(db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _ensure_admin(current_user)
    rows = (await db.scalars(select(OperatorPackageRequest).order_by(OperatorPackageRequest.created_at.desc()))).all()
    return [{
        'id': row.id, 'tenant_id': row.tenant_id, 'quantity': row.quantity,
        'package_type': row.package_type, 'amount': row.amount,
        'status': row.status, 'has_receipt': bool(row.receipt_path),
        'created_at': row.created_at.isoformat() + 'Z',
    } for row in rows]


@router.get('/operator-packages/requests/{request_id}/receipt')
async def download_operator_package_receipt(
    request_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _ensure_admin(current_user)
    row = await db.get(OperatorPackageRequest, request_id)
    if row is None or not row.receipt_path:
        raise HTTPException(status_code=404, detail='Comprovante não encontrado')
    path = Path(row.receipt_path).resolve()
    root = Path('/app/storage/operator_packages').resolve()
    if root not in path.parents or not path.is_file():
        raise HTTPException(status_code=404, detail='Comprovante não encontrado')
    return FileResponse(path, filename=path.name)


@router.post('/operator-packages/requests/{request_id}/{decision}')
async def review_operator_package_request(request_id: str, decision: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _ensure_admin(current_user)
    if decision not in {'approve', 'reject'}:
        raise HTTPException(status_code=422, detail='Decision must be approve or reject')
    row = await db.scalar(select(OperatorPackageRequest).where(OperatorPackageRequest.id == request_id))
    if row is None:
        raise HTTPException(status_code=404, detail='Solicitação não encontrada')
    previous = row.status
    row.status = 'approved' if decision == 'approve' else 'rejected'
    row.reviewed_by = current_user.id
    _audit(db, current_user, 'operator_package.reviewed', 'operator_package',
           row.id, row.tenant_id, {'before': previous, 'after': row.status})
    await db.commit()
    return {'id': row.id, 'status': row.status}
