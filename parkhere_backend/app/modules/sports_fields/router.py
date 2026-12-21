from datetime import date, datetime, timedelta, timezone
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field, field_validator
from sqlalchemy import and_, func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_db
from app.core.config import settings
from app.core.dependencies import get_current_user
from app.core.push_service import PushService
from app.modules.parkings.models import Parking
from app.modules.users.models.user_model import User
from app.modules.users.models.user_model_role_enum import UserRoleEnum
from .models import SportsField, SportsFieldReservation, SportsFieldReview, SportsReservationParticipant, SportsTeamAssignment, SportsSkillRating, SportsExtraService
import json
from app.modules.users.customer_onboarding_service import CustomerOnboardingService

router = APIRouter(prefix="/sports", tags=["Sports fields"])


class FieldInput(BaseModel):
    name: str = Field(min_length=2, max_length=120)
    field_type: str = Field(default="society", min_length=2, max_length=40)
    description: str | None = Field(default=None, max_length=1000)
    capacity: int = Field(default=10, ge=1, le=500)
    quantity: int = Field(default=1, ge=1, le=500)
    price_per_hour: float = Field(default=0, ge=0)
    is_active: bool = True
    is_blocked: bool = False

    @field_validator("name", "field_type", "description", mode="before")
    @classmethod
    def strip_text(cls, value):
        return value.strip() if isinstance(value, str) else value


class SportsReservationInput(BaseModel):
    field_id: str
    starts_at: datetime
    ends_at: datetime
    notes: str | None = Field(default=None, max_length=1000)
    extra_service_ids: list[str] = Field(default_factory=list, max_length=20)

    @field_validator("ends_at")
    @classmethod
    def valid_end(cls, value, info):
        starts = info.data.get("starts_at")
        if starts and value <= starts:
            raise ValueError("O horário final deve ser posterior ao inicial")
        if starts and value - starts > timedelta(hours=24):
            raise ValueError("A reserva não pode ultrapassar 24 horas")
        return value


class SportsExtraServiceInput(BaseModel):
    name: str = Field(min_length=2, max_length=120)
    description: str | None = Field(default=None, max_length=1000)
    pricing_mode: str = Field(default="fixed", pattern="^(fixed|hourly)$")
    price: float = Field(default=0, ge=0)
    is_active: bool = True

class SportsRecurringReservationInput(SportsReservationInput):
    recurrence_until: date

    @field_validator("recurrence_until")
    @classmethod
    def valid_until(cls, value, info):
        starts = info.data.get("starts_at")
        if starts and value <= starts.date():
            raise ValueError("A data final deve ser posterior à primeira ocorrência")
        if starts and value > starts.date() + timedelta(days=366):
            raise ValueError("A recorrência pode ter no máximo 12 meses")
        return value


class SportsPaymentInput(BaseModel):
    method: str = Field(default="pix", pattern="^(pix|credit_card|debit_card|cash)$")
    participant_id: str | None = None
    transaction_number: str | None = Field(default=None, max_length=120)


class SportsReviewInput(BaseModel):
    service_rating: int = Field(ge=1, le=5)
    space_rating: int = Field(ge=1, le=5)
    comment: str | None = Field(default=None, max_length=1000)

    @field_validator("comment", mode="before")
    @classmethod
    def strip_comment(cls, value):
        return value.strip() if isinstance(value, str) else value


class SportsParticipantInput(BaseModel):
    cpf: str = Field(min_length=11, max_length=14)
    name: str | None = Field(default=None, max_length=255)
    email: str | None = Field(default=None, max_length=255)
    phone: str | None = Field(default=None, max_length=20)


class SportsParticipantPreRegistrationInput(SportsParticipantInput):
    pass


class SportsSkillRatingInput(BaseModel):
    participant_id: str
    skill_key: str = Field(min_length=2, max_length=60)
    rating: int = Field(ge=1, le=10)


class SportsTeamAssignmentInput(BaseModel):
    participant_id: str
    team: str = Field(default="blue", pattern="^(blue|red|green|yellow)$")
    role: str = Field(default="player", pattern="^(player|coach)$")
    position: str | None = Field(default=None, max_length=60)
    is_reserve: bool = False


class SportsModuleSettingsInput(BaseModel):
    approval_mode: str = Field(default="recurring", pattern="^(none|recurring|all)$")
    allow_split_payment: bool = True
    checkin_mode: str = Field(default="checkin_checkout", pattern="^(none|checkin|checkin_checkout)$")
    min_duration_minutes: int = Field(default=60, ge=60, le=1440)
    time_increment_minutes: int = Field(default=10, ge=5, le=60)
    payment_methods: list[str] = Field(default_factory=lambda: ["pix", "credit_card", "debit_card", "cash"], max_length=4)
    online_payment_enabled: bool = True


def _payload(field: SportsField) -> dict:
    return {
        "id": field.id,
        "parking_id": field.parking_id,
        "name": field.name,
        "field_type": field.field_type,
        "description": field.description,
        "capacity": field.capacity,
        "quantity": field.quantity,
        "price_per_hour": field.price_per_hour,
        "is_active": field.is_active,
        "is_blocked": field.is_blocked,
    }


def _reservation_payload(row: SportsFieldReservation, review: SportsFieldReview | None = None) -> dict:
    def iso(value):
        if value is None:
            return None
        if value.tzinfo is None:
            value = value.replace(tzinfo=timezone.utc)
        return value.isoformat()

    return {
        "id": row.id,
        "reservation_number": f"ESP-{row.id[:8].upper()}",
        "field_id": row.field_id,
        "starts_at": iso(row.starts_at),
        "ends_at": iso(row.ends_at),
        "status": row.status,
        "payment_status": row.payment_status,
        "payment_method": row.payment_method,
        "total_amount": row.total_amount,
        "extra_amount": row.extra_amount,
        "extras": json.loads(row.extras or "[]"),
        "checked_in_at": iso(row.checked_in_at),
        "checked_out_at": iso(row.checked_out_at),
        "recurrence_group_id": row.recurrence_group_id,
        "recurrence_until": iso(row.recurrence_until),
        "review": {
            "service_rating": review.service_rating,
            "space_rating": review.space_rating,
            "comment": review.comment,
        } if review else None,
    }


async def _unit(db: AsyncSession, unit_id: str, user: User | None = None) -> Parking:
    query = select(Parking).where(Parking.id == unit_id, Parking.is_active.is_(True))
    if user is not None and user.role != UserRoleEnum.CUSTOMER:
        query = query.where(Parking.tenant_id == user.tenant_id)
    unit = await db.scalar(query)
    if unit is None:
        raise HTTPException(status_code=404, detail="Unidade esportiva não encontrada")
    return unit


async def _auto_checkout_ended(db: AsyncSession, rows: list[SportsFieldReservation]) -> None:
    """Close simple field reservations after their scheduled end time."""
    now = datetime.now(timezone.utc)
    changed = False
    for row in rows:
        ends_at = row.ends_at
        if ends_at.tzinfo is None:
            ends_at = ends_at.replace(tzinfo=timezone.utc)
        if row.status == "checked_in" and ends_at <= now:
            row.status = "completed"
            row.checked_out_at = ends_at
            changed = True
    if changed:
        await db.commit()


async def _reservation_titular_id(db: AsyncSession, row: SportsFieldReservation) -> str | None:
    """Resolve the titular for both customer- and staff-created bookings."""
    if row.customer_user_id:
        return row.customer_user_id
    return await db.scalar(select(SportsReservationParticipant.user_id).where(
        SportsReservationParticipant.reservation_id == row.id,
        SportsReservationParticipant.user_id.is_not(None),
    ).order_by(SportsReservationParticipant.created_at))


def _partner(user: User) -> None:
    if user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.PARKING_ADMIN, UserRoleEnum.OPERATOR}:
        raise HTTPException(status_code=403, detail="Acesso restrito à equipe do parceiro")


@router.get("/units/{unit_id}/fields/public")
async def public_fields(unit_id: str, db: AsyncSession = Depends(get_db)):
    unit = await _unit(db, unit_id)
    rows = await db.scalars(select(SportsField).where(
        SportsField.parking_id == unit.id,
        SportsField.is_active.is_(True),
    ).order_by(SportsField.name))
    fields = rows.all()
    available_by_type = {}
    for row in fields:
        if row.is_active and not row.is_blocked:
            available_by_type[row.field_type] = available_by_type.get(row.field_type, 0) + 1
    return {
        "unit": {"id": unit.id, "name": unit.name, "city": unit.city},
        "fields": [_payload(row) for row in fields],
        "available_by_type": available_by_type,
        "min_duration_minutes": unit.sports_min_duration_minutes or 60,
        "time_increment_minutes": unit.sports_time_increment_minutes or 10,
        "payment_methods": json.loads(unit.sports_payment_methods or "[]"),
        "online_payment_enabled": bool(unit.sports_online_payment_enabled),
    }


@router.get("/customers/me")
async def current_customer(db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    """Return the minimum titular projection used by a customer reservation."""
    if current_user.role != UserRoleEnum.CUSTOMER:
        raise HTTPException(status_code=403, detail="Apenas clientes podem consultar o próprio cadastro")
    return {
        "id": current_user.id,
        "name": current_user.name or current_user.firt_name,
        "cpf": current_user.cpf,
        "email": current_user.email,
        "phone": current_user.phone,
    }


@router.get("/customers/lookup")
async def lookup_customer(
    cpf: str = Query(min_length=11, max_length=14),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Find only a customer projection for participant invitations."""
    if current_user.role not in {
        UserRoleEnum.CUSTOMER,
        UserRoleEnum.OPERATOR,
        UserRoleEnum.PARTNER_MANAGER,
        UserRoleEnum.PARKING_ADMIN,
        UserRoleEnum.SUPER_ADMIN,
    }:
        raise HTTPException(status_code=403, detail="Perfil não pode consultar clientes")
    digits = "".join(char for char in cpf if char.isdigit())
    if len(digits) != 11:
        raise HTTPException(status_code=422, detail="CPF inválido")
    normalized_cpf = func.replace(func.replace(func.replace(User.cpf, ".", ""), "-", ""), " ", "")
    customer = await db.scalar(select(User).where(
        User.role == UserRoleEnum.CUSTOMER,
        User.deleted_at.is_(None),
        (User.cpf == digits) | (normalized_cpf == digits),
    ))
    if customer is None:
        return {"found": False, "customer": None}
    return {"found": True, "customer": {
        "id": customer.id,
        "name": customer.name or customer.firt_name,
        "cpf": customer.cpf,
        "email": customer.email,
        "phone": customer.phone,
    }}


@router.post("/customers/pre-register")
async def pre_register_customer(
    data: SportsParticipantPreRegistrationInput,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Validate/create a customer before a reservation is persisted."""
    if current_user.role not in {
        UserRoleEnum.CUSTOMER,
        UserRoleEnum.OPERATOR,
        UserRoleEnum.PARTNER_MANAGER,
        UserRoleEnum.PARKING_ADMIN,
        UserRoleEnum.SUPER_ADMIN,
    }:
        raise HTTPException(status_code=403, detail="Perfil não pode criar pré-cadastro")
    cpf = "".join(char for char in data.cpf if char.isdigit())
    if len(cpf) != 11:
        raise HTTPException(status_code=422, detail="CPF inválido")
    user, created, delivery = await CustomerOnboardingService.get_or_create(
        db,
        name=data.name or "Participante",
        cpf=cpf,
        email=data.email,
        phone=data.phone,
        source="Campos e quadras",
    )
    if user is None:
        raise HTTPException(status_code=422, detail="Informe nome e e-mail para criar o pré-cadastro")
    await db.commit()
    return {
        "created": created,
        "delivery": delivery,
        "customer": {
            "id": user.id,
            "name": user.name or user.firt_name,
            "cpf": user.cpf,
            "email": user.email,
            "phone": user.phone,
        },
    }


@router.get("/units/{unit_id}/fields")
async def list_fields(unit_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _partner(current_user)
    unit = await _unit(db, unit_id, current_user)
    rows = await db.scalars(select(SportsField).where(SportsField.parking_id == unit.id).order_by(SportsField.name))
    return [_payload(row) for row in rows.all()]


def _extra_payload(row: SportsExtraService) -> dict:
    return {"id": row.id, "name": row.name, "description": row.description, "pricing_mode": row.pricing_mode, "price": row.price, "is_active": row.is_active}


@router.get("/units/{unit_id}/extras")
async def list_extras(unit_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _partner(current_user)
    unit = await _unit(db, unit_id, current_user)
    rows = await db.scalars(select(SportsExtraService).where(SportsExtraService.parking_id == unit.id, SportsExtraService.deleted_at.is_(None)).order_by(SportsExtraService.name))
    return {"items": [_extra_payload(row) for row in rows.all()]}


@router.get("/units/{unit_id}/extras/public")
async def public_extras(unit_id: str, db: AsyncSession = Depends(get_db)):
    unit = await _unit(db, unit_id)
    rows = await db.scalars(select(SportsExtraService).where(SportsExtraService.parking_id == unit.id, SportsExtraService.is_active.is_(True), SportsExtraService.deleted_at.is_(None)).order_by(SportsExtraService.name))
    return {"items": [_extra_payload(row) for row in rows.all()]}


@router.post("/units/{unit_id}/extras", status_code=201)
async def create_extra(unit_id: str, data: SportsExtraServiceInput, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _partner(current_user)
    unit = await _unit(db, unit_id, current_user)
    row = SportsExtraService(tenant_id=unit.tenant_id, parking_id=unit.id, **data.model_dump())
    db.add(row); await db.commit(); await db.refresh(row)
    return _extra_payload(row)


@router.put("/units/{unit_id}/extras/{extra_id}")
async def update_extra(unit_id: str, extra_id: str, data: SportsExtraServiceInput, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _partner(current_user); unit = await _unit(db, unit_id, current_user)
    row = await db.scalar(select(SportsExtraService).where(SportsExtraService.id == extra_id, SportsExtraService.parking_id == unit.id, SportsExtraService.deleted_at.is_(None)))
    if row is None: raise HTTPException(status_code=404, detail="Serviço extra não encontrado")
    for key, value in data.model_dump().items(): setattr(row, key, value)
    await db.commit(); await db.refresh(row); return _extra_payload(row)


@router.delete("/units/{unit_id}/extras/{extra_id}")
async def delete_extra(unit_id: str, extra_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _partner(current_user); unit = await _unit(db, unit_id, current_user)
    row = await db.scalar(select(SportsExtraService).where(SportsExtraService.id == extra_id, SportsExtraService.parking_id == unit.id, SportsExtraService.deleted_at.is_(None)))
    if row is None: raise HTTPException(status_code=404, detail="Serviço extra não encontrado")
    row.is_active = False; await db.commit(); return {"id": extra_id, "is_active": False}


@router.get("/units/{unit_id}/settings")
async def module_settings(unit_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _partner(current_user)
    unit = await _unit(db, unit_id, current_user)
    return {
        "unit_id": unit.id,
        "approval_mode": unit.sports_approval_mode or "recurring",
        "allow_split_payment": bool(unit.sports_allow_split_payment),
        "checkin_mode": unit.sports_checkin_mode or "checkin_checkout",
        "min_duration_minutes": unit.sports_min_duration_minutes or 60,
        "time_increment_minutes": unit.sports_time_increment_minutes or 10,
        "payment_methods": json.loads(unit.sports_payment_methods or "[]"),
        "online_payment_enabled": bool(unit.sports_online_payment_enabled),
        "operating_hours": unit.operating_hours,
        "address": unit.address,
        "name": unit.name,
    }


@router.put("/units/{unit_id}/settings")
async def update_module_settings(unit_id: str, data: SportsModuleSettingsInput, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _partner(current_user)
    unit = await _unit(db, unit_id, current_user)
    if current_user.role == UserRoleEnum.OPERATOR:
        raise HTTPException(status_code=403, detail="Somente o gestor pode configurar o módulo")
    unit.sports_approval_mode = data.approval_mode
    unit.sports_allow_split_payment = data.allow_split_payment
    unit.sports_checkin_mode = data.checkin_mode
    unit.sports_min_duration_minutes = data.min_duration_minutes
    unit.sports_time_increment_minutes = data.time_increment_minutes
    unit.sports_payment_methods = json.dumps(data.payment_methods)
    unit.sports_online_payment_enabled = data.online_payment_enabled
    await db.commit()
    return {"unit_id": unit.id, "approval_mode": unit.sports_approval_mode, "allow_split_payment": unit.sports_allow_split_payment, "checkin_mode": unit.sports_checkin_mode, "min_duration_minutes": unit.sports_min_duration_minutes, "time_increment_minutes": unit.sports_time_increment_minutes, "payment_methods": data.payment_methods, "online_payment_enabled": data.online_payment_enabled}


@router.get("/units/{unit_id}/calendar/public")
async def public_calendar(unit_id: str, day: date = Query(...), db: AsyncSession = Depends(get_db)):
    """Disponibilidade pública para o cliente escolher somente horários livres."""
    unit = await _unit(db, unit_id)
    start = datetime.combine(day, datetime.min.time()).replace(tzinfo=timezone.utc)
    end = start + timedelta(days=1)
    rows = await db.scalars(select(SportsFieldReservation).where(
        SportsFieldReservation.parking_id == unit.id,
        SportsFieldReservation.starts_at < end,
        SportsFieldReservation.ends_at > start,
        SportsFieldReservation.status.in_(["pending", "confirmed", "checked_in"]),
    ).order_by(SportsFieldReservation.starts_at))
    def iso(value):
        if value.tzinfo is None:
            value = value.replace(tzinfo=timezone.utc)
        return value.isoformat()
    return [{
        "field_id": row.field_id,
        "starts_at": iso(row.starts_at),
        "ends_at": iso(row.ends_at),
        "status": row.status,
    } for row in rows.all()]


@router.post("/units/{unit_id}/fields", status_code=201)
async def create_field(unit_id: str, data: FieldInput, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _partner(current_user)
    unit = await _unit(db, unit_id, current_user)
    if current_user.role == UserRoleEnum.OPERATOR:
        raise HTTPException(status_code=403, detail="Somente o gestor pode cadastrar campos")
    row = SportsField(tenant_id=current_user.tenant_id, parking_id=unit.id, **data.model_dump())
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return _payload(row)


@router.put("/units/{unit_id}/fields/{field_id}")
async def update_field(unit_id: str, field_id: str, data: FieldInput, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _partner(current_user)
    await _unit(db, unit_id, current_user)
    if current_user.role == UserRoleEnum.OPERATOR:
        raise HTTPException(status_code=403, detail="Somente o gestor pode editar campos")
    row = await db.scalar(select(SportsField).where(SportsField.id == field_id, SportsField.parking_id == unit_id, SportsField.tenant_id == current_user.tenant_id))
    if row is None:
        raise HTTPException(status_code=404, detail="Campo não encontrado")
    for key, value in data.model_dump().items():
        setattr(row, key, value)
    await db.commit()
    await db.refresh(row)
    return _payload(row)


@router.delete("/units/{unit_id}/fields/{field_id}")
async def delete_field(unit_id: str, field_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    """Desativa um campo sem apagar reservas e histórico."""
    _partner(current_user)
    await _unit(db, unit_id, current_user)
    if current_user.role == UserRoleEnum.OPERATOR:
        raise HTTPException(status_code=403, detail="Somente o gestor pode excluir campos")
    row = await db.scalar(select(SportsField).where(
        SportsField.id == field_id,
        SportsField.parking_id == unit_id,
        SportsField.tenant_id == current_user.tenant_id,
    ))
    if row is None:
        raise HTTPException(status_code=404, detail="Campo não encontrado")
    row.is_active = False
    await db.commit()
    return {"id": row.id, "is_active": False}


@router.get("/units/{unit_id}/calendar")
async def calendar(unit_id: str, day: date = Query(...), db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    _partner(current_user)
    await _unit(db, unit_id, current_user)
    start = datetime.combine(day, datetime.min.time()).replace(tzinfo=timezone.utc)
    end = start + timedelta(days=1)
    rows = await db.scalars(select(SportsFieldReservation).where(
        SportsFieldReservation.parking_id == unit_id,
        SportsFieldReservation.starts_at < end,
        SportsFieldReservation.ends_at > start,
        SportsFieldReservation.status.in_(["pending", "confirmed", "checked_in"]),
    ).order_by(SportsFieldReservation.starts_at))
    rows = rows.all()
    await _auto_checkout_ended(db, rows)
    user_ids = {row.customer_user_id for row in rows if row.customer_user_id}
    users = (await db.scalars(select(User).where(User.id.in_(user_ids)))).all() if user_ids else []
    names = {user.id: user.name or user.firt_name for user in users}
    reservation_ids = [row.id for row in rows]
    participant_rows = (await db.scalars(select(SportsReservationParticipant).where(
        SportsReservationParticipant.reservation_id.in_(reservation_ids),
    ).order_by(SportsReservationParticipant.created_at))).all() if reservation_ids else []
    participant_names = {}
    for participant in participant_rows:
        participant_names.setdefault(participant.reservation_id, participant.name)

    def iso(value):
        if value.tzinfo is None:
            value = value.replace(tzinfo=timezone.utc)
        return value.isoformat()

    return [{"id": row.id, "field_id": row.field_id, "customer_user_id": row.customer_user_id, "customer_name": names.get(row.customer_user_id) or participant_names.get(row.id), "starts_at": iso(row.starts_at), "ends_at": iso(row.ends_at), "status": row.status, "payment_status": row.payment_status, "payment_method": row.payment_method, "total_amount": row.total_amount, "checked_in_at": iso(row.checked_in_at) if row.checked_in_at else None, "checked_out_at": iso(row.checked_out_at) if row.checked_out_at else None, "recurrence_group_id": row.recurrence_group_id, "recurrence_until": iso(row.recurrence_until) if row.recurrence_until else None} for row in rows]


@router.post("/reservations", status_code=201)
async def create_reservation(data: SportsReservationInput, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    if current_user.role not in {UserRoleEnum.CUSTOMER, UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.PARKING_ADMIN, UserRoleEnum.OPERATOR}:
        raise HTTPException(status_code=403, detail="Usuário sem permissão para reservar")
    if data.starts_at.tzinfo is None or data.ends_at.tzinfo is None:
        raise HTTPException(status_code=422, detail="Informe data e hora com fuso")
    if data.starts_at.astimezone(timezone.utc) <= datetime.now(timezone.utc):
        raise HTTPException(status_code=422, detail="Não é possível reservar um horário que já passou")
    field = await db.scalar(select(SportsField).where(SportsField.id == data.field_id, SportsField.is_active.is_(True)))
    if field is None or field.is_blocked:
        raise HTTPException(status_code=409, detail="Campo indisponível")
    overlapping = await db.scalars(select(SportsFieldReservation).where(
        SportsFieldReservation.field_id == field.id,
        SportsFieldReservation.status.in_(["pending", "confirmed", "checked_in"]),
        SportsFieldReservation.starts_at < data.ends_at,
        SportsFieldReservation.ends_at > data.starts_at,
    ))
    if len(overlapping.all()) >= max(1, field.quantity):
        raise HTTPException(status_code=409, detail="Horário já reservado")
    hours = (data.ends_at - data.starts_at).total_seconds() / 3600
    selected_extras = []
    if data.extra_service_ids:
        selected_extras = (await db.scalars(select(SportsExtraService).where(
            SportsExtraService.id.in_(data.extra_service_ids),
            SportsExtraService.parking_id == field.parking_id,
            SportsExtraService.is_active.is_(True),
            SportsExtraService.deleted_at.is_(None),
        ))).all()
        if len(selected_extras) != len(set(data.extra_service_ids)):
            raise HTTPException(status_code=422, detail="Um dos serviços opcionais não está disponível")
    extra_amount = round(sum((extra.price * hours) if extra.pricing_mode == "hourly" else extra.price for extra in selected_extras), 2)
    total_amount = round(field.price_per_hour * hours + extra_amount, 2)
    row = SportsFieldReservation(
        tenant_id=field.tenant_id,
        parking_id=field.parking_id,
        field_id=field.id,
        customer_user_id=current_user.id if current_user.role == UserRoleEnum.CUSTOMER else None,
        created_by_id=current_user.id,
        starts_at=data.starts_at,
        ends_at=data.ends_at,
        status="pending",
        payment_status="pending",
        total_amount=total_amount,
        extra_amount=extra_amount,
        extras=json.dumps([_extra_payload(extra) for extra in selected_extras], ensure_ascii=False),
        notes=data.notes,
    )
    db.add(row)
    await db.commit()
    await db.refresh(row)
    await PushService.notify_tenant_staff(
        db,
        row.tenant_id,
        "Nova reserva recebida",
        f"Uma reserva foi criada para {field.name}.",
        data={"reservation_id": row.id, "service_type": "sports_field"},
        exclude_user_id=current_user.id,
    )
    await db.commit()
    if current_user.role == UserRoleEnum.CUSTOMER:
        db.add(SportsReservationParticipant(
            tenant_id=row.tenant_id, reservation_id=row.id, user_id=current_user.id,
            name=current_user.name or current_user.firt_name or "Titular", cpf=current_user.cpf or f"U{current_user.id.replace('-', '')[:13]}", email=current_user.email,
            phone=current_user.phone, status="accepted", payment_status="pending",
            payment_amount=row.total_amount,
        ))
        await db.commit()
    return _reservation_payload(row)


@router.get("/reservations/{reservation_id}/participants")
async def list_participants(reservation_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    row = await db.scalar(select(SportsFieldReservation).where(SportsFieldReservation.id == reservation_id))
    if row is None:
        raise HTTPException(status_code=404, detail="Reserva não encontrada")
    participant_user = await db.scalar(select(SportsReservationParticipant.user_id).where(
        SportsReservationParticipant.reservation_id == reservation_id,
        SportsReservationParticipant.user_id.is_not(None),
    ).order_by(SportsReservationParticipant.created_at))
    # For staff-created bookings the first persisted participant is the
    # titular (the booking form adds the titular before invited players).
    titular_id = row.customer_user_id or participant_user
    allowed = titular_id == current_user.id or (current_user.role in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.PARKING_ADMIN, UserRoleEnum.OPERATOR} and row.tenant_id == current_user.tenant_id)
    if not allowed:
        raise HTTPException(status_code=403, detail="Reserva fora do escopo do usuário")
    participants = (await db.scalars(select(SportsReservationParticipant).where(SportsReservationParticipant.reservation_id == reservation_id).order_by(SportsReservationParticipant.created_at))).all()
    if current_user.role == UserRoleEnum.CUSTOMER and row.customer_user_id != current_user.id:
        participants = [p for p in participants if p.user_id == current_user.id]
    return [{"id": p.id, "user_id": p.user_id, "name": p.name, "cpf": p.cpf, "email": p.email, "phone": p.phone, "status": p.status, "payment_status": p.payment_status, "payment_amount": p.payment_amount, "payment_method": p.payment_method, "payment_transaction_number": p.payment_transaction_number, "notification_message": p.notification_message} for p in participants]


@router.post("/reservations/{reservation_id}/participants", status_code=201)
async def add_participant(reservation_id: str, data: SportsParticipantInput, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    row = await db.scalar(select(SportsFieldReservation).where(SportsFieldReservation.id == reservation_id))
    if row is None:
        raise HTTPException(status_code=404, detail="Reserva não encontrada")
    if row.status in {"completed", "cancelled"}:
        raise HTTPException(status_code=409, detail="Não é possível adicionar participantes após a reserva ser finalizada")
    starts_at = row.starts_at
    if starts_at.tzinfo is None:
        starts_at = starts_at.replace(tzinfo=timezone.utc)
    if datetime.now(timezone.utc) >= starts_at:
        raise HTTPException(status_code=409, detail="Não é possível alterar participantes após o início da reserva")
    titular_participant = await db.scalar(select(SportsReservationParticipant.id).where(
        SportsReservationParticipant.reservation_id == reservation_id,
        SportsReservationParticipant.user_id == current_user.id,
    ))
    allowed = row.customer_user_id == current_user.id or titular_participant is not None or (current_user.role in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.PARKING_ADMIN, UserRoleEnum.OPERATOR} and row.tenant_id == current_user.tenant_id)
    if not allowed:
        raise HTTPException(status_code=403, detail="Reserva fora do escopo do usuário")
    cpf = ''.join(char for char in data.cpf if char.isdigit())
    if await db.scalar(select(SportsReservationParticipant.id).where(SportsReservationParticipant.reservation_id == reservation_id, SportsReservationParticipant.cpf == cpf)):
        raise HTTPException(status_code=409, detail="Este CPF já está nesta reserva")
    user, created, _delivery = await CustomerOnboardingService.get_or_create(db, name=data.name or "Participante", cpf=cpf, email=data.email, phone=data.phone, source="Campos e quadras")
    if user is None and not data.email:
        raise HTTPException(status_code=422, detail="Informe o e-mail do participante para criar o pré-cadastro")
    name = user.name if user else (data.name or "Participante")
    activation_url = CustomerOnboardingService.activation_url(user) if user and user.must_change_password else settings.PUBLIC_APP_URL
    message = (
        f"Olá, {name}! Parabéns, você foi convocado para esta reserva no ServiceHub.\n\n"
        f"Data e horário: {row.starts_at.strftime('%d/%m/%Y às %H:%M')}\n"
        f"Acesse seu pré-cadastro: {activation_url}\n"
        f"Acesso Web: {settings.PUBLIC_APP_URL}\n"
        f"Android: {settings.ANDROID_DOWNLOAD_URL or 'disponível em breve'}\n"
        f"Apple: {settings.IOS_DOWNLOAD_URL or 'disponível em breve'}"
    )
    participant = SportsReservationParticipant(tenant_id=row.tenant_id, reservation_id=row.id, user_id=user.id if user else None, name=name, cpf=cpf, email=user.email if user else data.email, phone=user.phone if user else data.phone, status="pending_registration" if created else "invite_sent", payment_status="pending", payment_amount=round(row.total_amount, 2), notification_message=message, invited_at=datetime.now(timezone.utc))
    db.add(participant)
    existing_participants = (await db.scalars(select(SportsReservationParticipant).where(SportsReservationParticipant.reservation_id == reservation_id))).all()
    share = round(row.total_amount / (len(existing_participants) + 1), 2)
    for existing in existing_participants:
        existing.payment_amount = share
    participant.payment_amount = share
    await db.commit()
    await db.refresh(participant)
    return {"id": participant.id, "user_id": participant.user_id, "name": participant.name, "cpf": participant.cpf, "email": participant.email, "phone": participant.phone, "status": participant.status, "payment_status": participant.payment_status, "payment_amount": participant.payment_amount, "created_customer": created, "notification": "push_pending", "message": message, "activation_url": activation_url}


@router.post("/reservations/{reservation_id}/participants/{participant_id}/resend-activation")
async def resend_participant_activation(
    reservation_id: str,
    participant_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Resend the temporary activation link to a pre-registered participant."""
    _partner(current_user)
    row = await db.scalar(select(SportsFieldReservation).where(SportsFieldReservation.id == reservation_id))
    participant = await db.scalar(select(SportsReservationParticipant).where(
        SportsReservationParticipant.id == participant_id,
        SportsReservationParticipant.reservation_id == reservation_id,
    ))
    if row is None or participant is None or row.tenant_id != current_user.tenant_id:
        raise HTTPException(status_code=404, detail="Participante não encontrado nesta reserva")
    if not participant.email:
        raise HTTPException(status_code=422, detail="O participante precisa de e-mail para receber o link de ativação")
    user = await db.scalar(select(User).where(User.id == participant.user_id, User.role == UserRoleEnum.CUSTOMER)) if participant.user_id else None
    if user is None:
        user = await CustomerOnboardingService.find_by_email(db, participant.email)
    if user is None:
        raise HTTPException(status_code=404, detail="Conta de cliente não encontrada")
    activation_url, delivered = CustomerOnboardingService._activation_message(user, "Campos e quadras")
    user.must_change_password = True
    user.temporary_password_expires_at = datetime.now(timezone.utc) + timedelta(hours=48)
    participant.status = "invite_sent"
    await db.commit()
    message = (
        f"Olá, {participant.name}! Parabéns, você foi convocado para esta reserva no ServiceHub.\n\n"
        f"Acesse seu pré-cadastro: {activation_url}\n"
        f"Acesso Web: {settings.PUBLIC_APP_URL}\n"
        f"Android: {settings.ANDROID_DOWNLOAD_URL or 'disponível em breve'}\n"
        f"Apple: {settings.IOS_DOWNLOAD_URL or 'disponível em breve'}"
    )
    return {"participant_id": participant.id, "email_sent": delivered, "activation_url": activation_url, "message": message}


@router.get("/reservations/{reservation_id}/teams")
async def list_teams(reservation_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    row = await db.scalar(select(SportsFieldReservation).where(SportsFieldReservation.id == reservation_id))
    if row is None:
        raise HTTPException(status_code=404, detail="Reserva não encontrada")
    titular_id = await _reservation_titular_id(db, row)
    allowed = titular_id == current_user.id or (current_user.role in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.PARKING_ADMIN, UserRoleEnum.OPERATOR} and row.tenant_id == current_user.tenant_id)
    if not allowed:
        raise HTTPException(status_code=403, detail="Reserva fora do escopo do usuário")
    participants = (await db.scalars(select(SportsReservationParticipant).where(SportsReservationParticipant.reservation_id == reservation_id))).all()
    assignments = (await db.scalars(select(SportsTeamAssignment).where(SportsTeamAssignment.reservation_id == reservation_id))).all()
    return {"participants": [{"id": p.id, "name": p.name, "status": p.status} for p in participants], "assignments": [{"id": a.id, "participant_id": a.participant_id, "team": a.team, "role": a.role, "position": a.position, "is_reserve": a.is_reserve} for a in assignments]}


@router.post("/reservations/{reservation_id}/teams", status_code=201)
async def assign_team(reservation_id: str, data: SportsTeamAssignmentInput, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    """Assign a participant to a team/position. The titular or partner staff may edit."""
    row = await db.scalar(select(SportsFieldReservation).where(SportsFieldReservation.id == reservation_id))
    if row is None:
        raise HTTPException(status_code=404, detail="Reserva não encontrada")
    titular_id = await _reservation_titular_id(db, row)
    allowed = titular_id == current_user.id or (current_user.role in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.PARKING_ADMIN, UserRoleEnum.OPERATOR} and row.tenant_id == current_user.tenant_id)
    if not allowed:
        raise HTTPException(status_code=403, detail="Reserva fora do escopo do usuário")
    starts_at = row.starts_at
    if starts_at.tzinfo is None:
        starts_at = starts_at.replace(tzinfo=timezone.utc)
    if datetime.now(timezone.utc) >= starts_at:
        raise HTTPException(status_code=409, detail="A escalação não pode ser alterada após o início da reserva")
    participant = await db.scalar(select(SportsReservationParticipant).where(
        SportsReservationParticipant.id == data.participant_id,
        SportsReservationParticipant.reservation_id == reservation_id,
    ))
    if participant is None:
        raise HTTPException(status_code=404, detail="Participante não encontrado nesta reserva")
    assignment = await db.scalar(select(SportsTeamAssignment).where(
        SportsTeamAssignment.reservation_id == reservation_id,
        SportsTeamAssignment.participant_id == participant.id,
    ))
    if assignment is None:
        assignment = SportsTeamAssignment(reservation_id=reservation_id, participant_id=participant.id)
        db.add(assignment)
    assignment.team = data.team
    assignment.role = data.role
    assignment.position = data.position
    assignment.is_reserve = data.is_reserve
    await db.commit()
    await db.refresh(assignment)
    return {"id": assignment.id, "participant_id": assignment.participant_id, "team": assignment.team, "role": assignment.role, "position": assignment.position, "is_reserve": assignment.is_reserve}


@router.get("/reservations/{reservation_id}/skills")
async def list_skill_ratings(reservation_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    row = await db.scalar(select(SportsFieldReservation).where(SportsFieldReservation.id == reservation_id))
    if row is None:
        raise HTTPException(status_code=404, detail="Reserva não encontrada")
    allowed = row.customer_user_id == current_user.id or (current_user.role in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.PARKING_ADMIN, UserRoleEnum.OPERATOR} and row.tenant_id == current_user.tenant_id)
    if not allowed:
        raise HTTPException(status_code=403, detail="Reserva fora do escopo do usuário")
    ratings = (await db.scalars(select(SportsSkillRating).where(SportsSkillRating.reservation_id == reservation_id))).all()
    return [{"id": r.id, "evaluator_user_id": r.evaluator_user_id, "participant_id": r.participant_id, "skill_key": r.skill_key, "rating": r.rating} for r in ratings]


@router.post("/reservations/{reservation_id}/skills", status_code=201)
async def rate_skill(reservation_id: str, data: SportsSkillRatingInput, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    row = await db.scalar(select(SportsFieldReservation).where(SportsFieldReservation.id == reservation_id))
    if row is None or row.status not in {"completed", "checked_in"}:
        raise HTTPException(status_code=409, detail="A avaliação só fica disponível após a partida")
    evaluator = await db.scalar(select(SportsReservationParticipant).where(SportsReservationParticipant.reservation_id == reservation_id, SportsReservationParticipant.user_id == current_user.id))
    target = await db.scalar(select(SportsReservationParticipant).where(SportsReservationParticipant.id == data.participant_id, SportsReservationParticipant.reservation_id == reservation_id))
    if evaluator is None or target is None:
        raise HTTPException(status_code=403, detail="Somente participantes da mesma reserva podem avaliar")
    if target.user_id == current_user.id:
        raise HTTPException(status_code=422, detail="Você não pode avaliar a si mesmo")
    existing = await db.scalar(select(SportsSkillRating).where(SportsSkillRating.reservation_id == reservation_id, SportsSkillRating.evaluator_user_id == current_user.id, SportsSkillRating.participant_id == target.id, SportsSkillRating.skill_key == data.skill_key))
    if existing is not None:
        raise HTTPException(status_code=409, detail="Esta habilidade já foi avaliada")
    rating = SportsSkillRating(reservation_id=reservation_id, evaluator_user_id=current_user.id, participant_id=target.id, skill_key=data.skill_key, rating=data.rating)
    db.add(rating)
    await db.commit()
    return {"id": rating.id, "participant_id": target.id, "skill_key": rating.skill_key, "rating": rating.rating}


@router.post("/reservations/recurring", status_code=201)
async def create_recurring_reservation(data: SportsRecurringReservationInput, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    """Cria ocorrências semanais pendentes; o gestor aprova antes da cobrança."""
    if current_user.role not in {UserRoleEnum.CUSTOMER, UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.PARKING_ADMIN, UserRoleEnum.OPERATOR}:
        raise HTTPException(status_code=403, detail="Usuário sem permissão para reservar")
    if data.starts_at.tzinfo is None or data.ends_at.tzinfo is None:
        raise HTTPException(status_code=422, detail="Informe data e hora com fuso")
    field = await db.scalar(select(SportsField).where(SportsField.id == data.field_id, SportsField.is_active.is_(True)))
    if field is None or field.is_blocked:
        raise HTTPException(status_code=409, detail="Campo indisponível")
    group_id = str(uuid4())
    occurrences = []
    current_start = data.starts_at
    current_end = data.ends_at
    while current_start.date() <= data.recurrence_until:
        conflict = await db.scalar(select(SportsFieldReservation).where(
            SportsFieldReservation.field_id == field.id,
            SportsFieldReservation.status.in_(["pending", "confirmed", "checked_in"]),
            SportsFieldReservation.starts_at < current_end,
            SportsFieldReservation.ends_at > current_start,
        ))
        if conflict is not None:
            raise HTTPException(status_code=409, detail=f"Horário indisponível em {current_start.date().isoformat()}")
        hours = (current_end - current_start).total_seconds() / 3600
        occurrences.append(SportsFieldReservation(
            tenant_id=field.tenant_id, parking_id=field.parking_id, field_id=field.id,
            customer_user_id=current_user.id if current_user.role == UserRoleEnum.CUSTOMER else None,
            created_by_id=current_user.id, starts_at=current_start, ends_at=current_end,
            status="pending", payment_status="pending", total_amount=round(field.price_per_hour * hours, 2),
            recurrence_group_id=group_id, recurrence_until=datetime.combine(data.recurrence_until, datetime.min.time(), tzinfo=data.starts_at.tzinfo),
        ))
        current_start += timedelta(days=7)
        current_end += timedelta(days=7)
    db.add_all(occurrences)
    await db.commit()
    return {"recurrence_group_id": group_id, "occurrences": len(occurrences), "status": "pending_approval", "payment_status": "scheduled", "message": "Solicitação recorrente enviada para aprovação do gestor."}


@router.get("/reservations/me")
async def my_reservations(db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    rows = await db.scalars(select(SportsFieldReservation).where(SportsFieldReservation.customer_user_id == current_user.id).order_by(SportsFieldReservation.starts_at.desc()))
    values = rows.all()
    await _auto_checkout_ended(db, values)
    result = []
    for row in values:
        review = await db.scalar(select(SportsFieldReview).where(SportsFieldReview.reservation_id == row.id))
        result.append(_reservation_payload(row, review))
    return result


@router.post("/reservations/{reservation_id}/review", status_code=201)
async def review_reservation(
    reservation_id: str,
    data: SportsReviewInput,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    row = await db.scalar(select(SportsFieldReservation).where(
        SportsFieldReservation.id == reservation_id,
        SportsFieldReservation.customer_user_id == current_user.id,
    ))
    if row is None:
        raise HTTPException(status_code=404, detail="Reserva de campo não encontrada")
    if row.status != "completed":
        raise HTTPException(status_code=409, detail="A avaliação fica disponível após o checkout")
    existing = await db.scalar(select(SportsFieldReview).where(SportsFieldReview.reservation_id == row.id))
    if existing is not None:
        raise HTTPException(status_code=409, detail="Esta reserva já foi avaliada")
    review = SportsFieldReview(
        tenant_id=row.tenant_id,
        reservation_id=row.id,
        customer_user_id=current_user.id,
        service_rating=data.service_rating,
        space_rating=data.space_rating,
        comment=data.comment,
    )
    db.add(review)
    await db.commit()
    await db.refresh(review)
    return {
        "id": review.id,
        "reservation_id": review.reservation_id,
        "service_rating": review.service_rating,
        "space_rating": review.space_rating,
        "comment": review.comment,
    }


@router.post("/reservations/{reservation_id}/approve")
async def approve_reservation(
    reservation_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _partner(current_user)
    if current_user.role == UserRoleEnum.OPERATOR:
        raise HTTPException(status_code=403, detail="Somente o gestor pode aprovar recorrências")
    row = await db.scalar(select(SportsFieldReservation).where(
        SportsFieldReservation.id == reservation_id,
        SportsFieldReservation.tenant_id == current_user.tenant_id,
    ))
    if row is None:
        raise HTTPException(status_code=404, detail="Reserva de campo não encontrada")
    group_id = row.recurrence_group_id
    query = select(SportsFieldReservation).where(
        SportsFieldReservation.tenant_id == current_user.tenant_id,
        SportsFieldReservation.recurrence_group_id == group_id,
    ) if group_id else select(SportsFieldReservation).where(SportsFieldReservation.id == row.id)
    rows = (await db.scalars(query)).all()
    for reservation in rows:
        reservation.status = "confirmed"
    await db.commit()
    return {"reservation_id": row.id, "recurrence_group_id": group_id, "approved_occurrences": len(rows), "status": "confirmed"}


@router.post("/reservations/{reservation_id}/cancel")
async def cancel_reservation(reservation_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    row = await db.scalar(select(SportsFieldReservation).where(SportsFieldReservation.id == reservation_id))
    if row is None:
        raise HTTPException(status_code=404, detail="Reserva não encontrada")
    allowed = row.customer_user_id == current_user.id or (current_user.role in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.PARKING_ADMIN, UserRoleEnum.OPERATOR} and row.tenant_id == current_user.tenant_id)
    if not allowed:
        raise HTTPException(status_code=403, detail="Reserva fora do escopo do usuário")
    if row.status in {"checked_in", "completed", "cancelled"}:
        raise HTTPException(status_code=409, detail="Reserva não pode ser cancelada neste status")
    row.status = "cancelled"
    if row.payment_status != "paid":
        row.payment_status = "cancelled"
    await db.commit()
    return {"id": row.id, "status": row.status, "payment_status": row.payment_status}


@router.post("/reservations/{reservation_id}/pay")
async def pay_reservation(
    reservation_id: str,
    data: SportsPaymentInput,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Mock payment used for homologation; Mercado Pago remains a later adapter."""
    row = await db.scalar(select(SportsFieldReservation).where(SportsFieldReservation.id == reservation_id))
    if row is None:
        raise HTTPException(status_code=404, detail="Reserva não encontrada")
    partner_role = current_user.role in {
        UserRoleEnum.PARTNER_MANAGER,
        UserRoleEnum.PARKING_ADMIN,
        UserRoleEnum.OPERATOR,
    }
    allowed = row.customer_user_id == current_user.id or (
        partner_role and row.tenant_id == current_user.tenant_id
    )
    if not allowed:
        raise HTTPException(status_code=403, detail="Reserva fora do escopo do usuário")
    if row.status in {"cancelled", "completed", "checked_in"}:
        raise HTTPException(status_code=409, detail="Reserva não aceita pagamento neste status")
    if data.participant_id:
        participant = await db.scalar(select(SportsReservationParticipant).where(
            SportsReservationParticipant.id == data.participant_id,
            SportsReservationParticipant.reservation_id == row.id,
        ))
        if participant is None:
            raise HTTPException(status_code=404, detail="Participante não encontrado nesta reserva")
        if current_user.role == UserRoleEnum.CUSTOMER and participant.user_id != current_user.id:
            raise HTTPException(status_code=403, detail="Você só pode pagar a sua participação")
        participant.payment_status = "paid"
        participant.payment_method = data.method
        participant.payment_transaction_number = data.transaction_number
        participants = (await db.scalars(select(SportsReservationParticipant).where(
            SportsReservationParticipant.reservation_id == row.id,
        ))).all()
        all_paid = bool(participants) and all(item.payment_status == "paid" for item in participants)
        if all_paid:
            row.payment_status = "paid"
            row.status = "confirmed"
        await db.commit()
        return {
            "id": row.id,
            "participant_id": participant.id,
            "status": row.status,
            "payment_status": participant.payment_status,
            "reservation_payment_status": row.payment_status,
            "payment_method": data.method,
            "transaction_number": data.transaction_number,
            "payment_amount": participant.payment_amount,
        }
    if row.payment_status == "paid":
        return {
            "id": row.id,
            "status": row.status,
            "payment_status": row.payment_status,
            "payment_method": row.payment_method,
            "total_amount": row.total_amount,
        }
    row.payment_status = "paid"
    row.status = "confirmed"
    row.payment_method = data.method
    await db.commit()
    return {
        "id": row.id,
        "status": row.status,
        "payment_status": row.payment_status,
        "payment_method": data.method,
        "total_amount": row.total_amount,
    }


async def _reservation_for_operation(
    reservation_id: str,
    db: AsyncSession,
    current_user: User,
) -> SportsFieldReservation:
    row = await db.scalar(select(SportsFieldReservation).where(
        SportsFieldReservation.id == reservation_id,
    ))
    if row is None:
        raise HTTPException(status_code=404, detail="Reserva não encontrada")
    partner_role = current_user.role in {
        UserRoleEnum.PARTNER_MANAGER,
        UserRoleEnum.PARKING_ADMIN,
        UserRoleEnum.OPERATOR,
    }
    titular_participant = await db.scalar(select(SportsReservationParticipant.id).where(
        SportsReservationParticipant.reservation_id == reservation_id,
        SportsReservationParticipant.user_id == current_user.id,
    ))
    owns_reservation = (
        current_user.role == UserRoleEnum.CUSTOMER
        and (row.customer_user_id == current_user.id or titular_participant is not None)
    )
    if not owns_reservation and not partner_role:
        raise HTTPException(status_code=403, detail="Acesso restrito à reserva")
    if partner_role and row.tenant_id != current_user.tenant_id:
        raise HTTPException(status_code=403, detail="Reserva fora do escopo da unidade")
    return row


@router.post("/reservations/{reservation_id}/checkin")
async def checkin_reservation(
    reservation_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Simple confirmation for field arrival; no photos or vehicle inspection."""
    row = await _reservation_for_operation(reservation_id, db, current_user)
    if row.status not in {"pending", "confirmed"}:
        raise HTTPException(status_code=409, detail="A reserva não está disponível para check-in")
    row.status = "checked_in"
    row.checked_in_at = datetime.now(timezone.utc)
    row.checked_in_by_id = current_user.id
    await db.commit()
    return {
        "id": row.id,
        "status": row.status,
        "checked_in_at": row.checked_in_at.isoformat(),
        "checked_in_by_id": row.checked_in_by_id,
    }


@router.post("/reservations/{reservation_id}/checkout")
async def checkout_reservation(
    reservation_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Simple confirmation for field departure; no photos or inspection."""
    row = await _reservation_for_operation(reservation_id, db, current_user)
    if row.status != "checked_in":
        raise HTTPException(status_code=409, detail="O check-in precisa ser realizado antes do checkout")
    row.status = "completed"
    row.checked_out_at = datetime.now(timezone.utc)
    row.checked_out_by_id = current_user.id
    await db.commit()
    return {
        "id": row.id,
        "status": row.status,
        "checked_out_at": row.checked_out_at.isoformat(),
        "checked_out_by_id": row.checked_out_by_id,
    }
