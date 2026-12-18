import json
import urllib.parse
import secrets
import re
import hashlib
from math import asin, cos, radians, sin, sqrt
from datetime import date, datetime, timedelta, timezone
from pathlib import Path
from fastapi import APIRouter, Depends, File, HTTPException, Query, UploadFile
from pydantic import BaseModel, Field
from sqlalchemy import func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.core.database import get_db
from app.core.dependencies import get_current_user
from app.core.push_service import PushService
from app.core.email_service import EmailService
from app.core.simple_pdf import write_text_pdf
from app.modules.users.models.user_model import User
from app.modules.users.models.user_model_role_enum import UserRoleEnum
from app.modules.users.customer_onboarding_service import CustomerOnboardingService
from app.modules.partners.models import PartnerProfile
from app.modules.partners.affiliate_models import AffiliateServiceLink
from app.modules.partners.operator_service_assignment_models import OperatorServiceAssignment
from .models import (
    TourismDeparture,
    TourismTripStop,
    TourismVehicleCheckin,
    TourismOperationIncident,
    TourismReservationParticipant,
    TourismPaymentIntent,
)
from .models import (
    TourismFleetItem,
    TourismFuelLog,
    TourismInventoryItem,
    TourismOffer,
    TourismReservation,
    TourismUnit,
)

router = APIRouter(prefix="/tourism", tags=["Tourism"])


class UnitCreate(BaseModel):
    parent_unit_id: str | None = None
    name: str = Field(min_length=2, max_length=160)
    responsible_name: str | None = Field(default=None, max_length=160)
    document_type: str | None = Field(default=None, pattern=r"^(cpf|cnpj)$")
    document_number: str | None = Field(default=None, max_length=20)
    address: str | None = Field(default=None, max_length=240)
    street: str | None = Field(default=None, max_length=160)
    number: str | None = Field(default=None, max_length=20)
    neighborhood: str | None = Field(default=None, max_length=120)
    postal_code: str | None = Field(default=None, max_length=12)
    description: str | None = None
    city: str | None = None
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)
    whatsapp_phone: str | None = None
    logo_url: str | None = None
    accepts_affiliates: bool = False
    operating_hours: dict = Field(default_factory=dict)
    checkin_method: str = Field(default="qr", pattern=r"^(qr|geolocation|manual)$")
    affiliate_commission_type: str = Field(default="percentage", pattern=r"^(percentage|fixed)$")
    affiliate_commission_value: float = Field(default=0, ge=0)
    operator_commission_type: str = Field(default="percentage", pattern=r"^(percentage|fixed)$")
    operator_commission_value: float = Field(default=0, ge=0)
    reservation_fee_mode: str = Field(default="none", pattern=r"^(none|percentage|fixed)$")
    reservation_fee_value: float = Field(default=0, ge=0)
    allow_operator_unpaid_confirmation: bool = False


class UnitUpdate(BaseModel):
    name: str | None = Field(default=None, min_length=2, max_length=160)
    responsible_name: str | None = Field(default=None, max_length=160)
    address: str | None = Field(default=None, max_length=240)
    city: str | None = Field(default=None, max_length=120)
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)
    whatsapp_phone: str | None = None
    logo_url: str | None = None
    description: str | None = None
    checkin_method: str | None = Field(default=None, pattern=r"^(qr|geolocation|manual)$")
    operating_hours: dict | None = None
    accepts_affiliates: bool | None = None


class OfferCreate(BaseModel):
    unit_id: str
    name: str = Field(min_length=2, max_length=160)
    offer_type: str = Field(default="passeio", min_length=2, max_length=40)
    description: str | None = None
    price: float = Field(default=0, ge=0)
    pricing_mode: str = Field(default="per_person", pattern=r"^(per_person|per_reservation)$")
    provider_type: str = Field(default="own", pattern=r"^(own|partner)$")
    provider_name: str | None = Field(default=None, max_length=160)
    agency_commission_per_person: float | None = Field(default=None, ge=0)
    affiliate_commission_type: str = Field(default="percentage", pattern=r"^(percentage|fixed)$")
    affiliate_commission_value: float = Field(default=0, ge=0)
    partner_cost_per_person: float | None = Field(default=None, ge=0)
    passage_price: float | None = Field(default=None, ge=0)
    transfer_price: float | None = Field(default=None, ge=0)
    attraction_price: float | None = Field(default=None, ge=0)
    passage_qr_payload: str | None = Field(default=None, max_length=2000)
    duration_minutes: int | None = Field(default=None, ge=1)
    # When transports are selected, capacity is derived from their passenger
    # capacities. The field remains optional for walking/self-guided offers.
    capacity_per_day: int | None = Field(default=None, ge=1)
    photos: list[str] = Field(default_factory=list, max_length=8)
    questionnaire: list[dict] = Field(default_factory=list, max_length=20)
    itinerary: list[dict] = Field(default_factory=list, max_length=30)
    boarding_instructions: str | None = Field(default=None, max_length=3000)
    max_discount_percent: float = Field(default=0, ge=0, le=100)
    fleet_id: str | None = None
    fleet_ids: list[str] = Field(default_factory=list, max_length=30)
    fuel_liters_per_trip: float | None = Field(default=None, ge=0)
    crew_capacity: int | None = Field(default=None, ge=0)
    reservation_fee_mode: str = Field(default="none", pattern=r"^(none|percentage|fixed)$")
    reservation_fee_value: float = Field(default=0, ge=0)


class OfferCloneRequest(BaseModel):
    """Fields that may change when duplicating an offer.

    A clone must be assigned to at least one different transport so that a
    second departure cannot accidentally consume the same fleet allocation.
    """
    name: str | None = Field(default=None, min_length=2, max_length=160)
    fleet_ids: list[str] = Field(min_length=1, max_length=30)


class DepartureCreate(BaseModel):
    offer_id: str
    departure_at: datetime
    fleet_id: str | None = None
    operator_id: str | None = None
    capacity: int = Field(ge=1)
    notes: str | None = Field(default=None, max_length=1000)


class FleetCreate(BaseModel):
    unit_id: str
    transport_mode: str = Field(pattern=r"^(terrestrial|aquatic|aerial)$")
    category: str = Field(min_length=2, max_length=40)
    name: str = Field(min_length=2, max_length=160)
    ownership_type: str = Field(default="owned", pattern=r"^(owned|partner)$")
    partner_name: str | None = Field(default=None, max_length=160)
    partner_contact: str | None = Field(default=None, max_length=40)
    serial_number: str | None = None
    registration_number: str | None = None
    passenger_capacity: int = Field(default=1, ge=1)
    crew_capacity: int = Field(default=1, ge=0)
    fuel_capacity_liters: float | None = Field(default=None, ge=0)
    engine_brand: str | None = None
    engine_model: str | None = None
    manual_url: str | None = None
    document_url: str | None = None


class InventoryCreate(BaseModel):
    unit_id: str
    name: str = Field(min_length=2, max_length=120)
    unit: str = "litro"
    quantity: float = Field(default=0, ge=0)
    minimum_quantity: float = Field(default=0, ge=0)


class FuelLogCreate(BaseModel):
    fleet_id: str
    reservation_id: str | None = None
    liters: float = Field(gt=0)
    cost: float | None = Field(default=None, ge=0)
    notes: str | None = None


class ReservationCreate(BaseModel):
    offer_id: str
    scheduled_date: datetime
    party_size: int = Field(default=1, ge=1)
    answers: dict = Field(default_factory=dict)
    customer_cpf: str | None = Field(default=None, max_length=14)
    customer_user_id: str | None = None
    departure_id: str | None = None
    booking_mode: str = Field(
        default="agent",
        pattern=r"^(agent|reservation|pay|waitlist|pre_reservation)$",
    )
    payment_method: str = Field(default="pix", pattern=r"^(pix|credit_card|debit_card|in_person)$")
    passengers: list[dict] = Field(default_factory=list, max_length=100)
    affiliate_code: str | None = Field(default=None, max_length=40)
    ref_link: str | None = Field(default=None, max_length=36)
    promotion_code: str | None = Field(default=None, max_length=40)


class ReservationConfirm(BaseModel):
    amount: float = Field(ge=0)
    payment_mode: str = Field(default="full", pattern=r"^(full|partial)$")


class ReservationAmountUpdate(BaseModel):
    amount: float = Field(gt=0)


class ReservationPayment(BaseModel):
    payment_mode: str = Field(default="full", pattern=r"^(full|partial)$")
    amount: float | None = Field(default=None, gt=0)


class TourismPaymentIntentCreate(BaseModel):
    """Temporary payment-method registration until the provider is enabled.

    ``transaction_reference`` is optional because PIX/card confirmation does
    not exist in this MVP phase.  It can be filled when a payment happens at
    the counter, but it never settles a reservation by itself.
    """
    method: str = Field(pattern=r"^(pix|credit_card|debit_card|in_person)$")
    amount: float | None = Field(default=None, gt=0)
    transaction_reference: str | None = Field(default=None, min_length=3, max_length=120)


class TourismManualPaymentConfirmation(BaseModel):
    """Staff reconciliation for the MVP.

    This is deliberately separate from ``payment-intents``: selecting PIX or
    card does not settle money. Only an authenticated operator/manager who
    checked the payment may move the reservation to paid/partial.
    """

    method: str = Field(pattern=r"^(pix|credit_card|debit_card|in_person)$")
    amount: float = Field(gt=0)
    transaction_reference: str | None = Field(default=None, min_length=3, max_length=120)


class VehicleCheckinCreate(BaseModel):
    # The inspection has five mandatory views: left, right, front, rear and
    # dashboard/interior. Keeping the contract exact avoids a false sense of
    # evidence when an operator records only one generic photo.
    photo_urls: list[str] = Field(min_length=5, max_length=5)
    checklist: list[dict] = Field(default_factory=list, max_length=30)
    fuel_before_liters: float | None = Field(default=None, ge=0)
    fuel_refueled_liters: float | None = Field(default=None, ge=0)
    meter_reading: float | None = Field(default=None, ge=0)
    notes: str | None = Field(default=None, max_length=1500)


class ParticipantCheckinCreate(BaseModel):
    participant_code: str | None = Field(default=None, max_length=48)
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)


class TripStopCreate(BaseModel):
    label: str = Field(min_length=1, max_length=160, pattern=r"\S")
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)


class OperationIncidentCreate(BaseModel):
    reservation_id: str | None = None
    description: str = Field(min_length=4, max_length=3000)
    photo_urls: list[str] = Field(default_factory=list, max_length=5)


class ReservationParticipantsAppend(BaseModel):
    passengers: list[dict] = Field(min_length=1, max_length=100)
    affiliate_code: str | None = Field(default=None, max_length=40)
    promotion_code: str | None = Field(default=None, max_length=40)


class ParticipantLifeVestUpdate(BaseModel):
    life_vest_requested: bool


class CommissionConfig(BaseModel):
    accepts_affiliates: bool
    affiliate_commission_type: str = Field(pattern=r"^(percentage|fixed)$")
    affiliate_commission_value: float = Field(ge=0)
    operator_commission_type: str = Field(pattern=r"^(percentage|fixed)$")
    operator_commission_value: float = Field(ge=0)


class ReservationPolicyConfig(BaseModel):
    reservation_fee_mode: str = Field(pattern=r"^(none|percentage|fixed)$")
    reservation_fee_value: float = Field(ge=0)
    allow_operator_unpaid_confirmation: bool = False


def _unit_payload(row: TourismUnit) -> dict:
    return {"id": row.id, "tenant_id": row.tenant_id, "parent_unit_id": row.parent_unit_id,
            "unit_kind": row.unit_kind, "name": row.name,
            "responsible_name": row.responsible_name, "document_type": row.document_type,
            "document_number": row.document_number, "address": row.address,
            "street": row.street, "number": row.number, "neighborhood": row.neighborhood,
            "postal_code": row.postal_code,
            "description": row.description, "city": row.city,
            "latitude": row.latitude, "longitude": row.longitude,
            "whatsapp_phone": row.whatsapp_phone, "logo_url": row.logo_url,
            "is_active": row.is_active, "accepts_affiliates": row.accepts_affiliates,
            "affiliate_commission_type": row.affiliate_commission_type,
            "affiliate_commission_value": row.affiliate_commission_value,
            "operator_commission_type": row.operator_commission_type,
            "operator_commission_value": row.operator_commission_value,
            "reservation_fee_mode": row.reservation_fee_mode,
            "reservation_fee_value": row.reservation_fee_value,
            "allow_operator_unpaid_confirmation": row.allow_operator_unpaid_confirmation,
            "checkin_method": row.checkin_method or "qr",
            "operating_hours": json.loads(row.operating_hours or "{}")}


def _offer_payload(row: TourismOffer) -> dict:
    try: photos = json.loads(row.photos or "[]")
    except json.JSONDecodeError: photos = []
    try: questionnaire = json.loads(row.questionnaire or "[]")
    except json.JSONDecodeError: questionnaire = []
    try: itinerary = json.loads(row.itinerary or "[]")
    except json.JSONDecodeError: itinerary = []
    try: fleet_ids = json.loads(row.fleet_ids or "[]")
    except json.JSONDecodeError: fleet_ids = []
    if not fleet_ids and row.fleet_id:
        fleet_ids = [row.fleet_id]
    return {"id": row.id, "unit_id": row.unit_id, "name": row.name, "offer_type": row.offer_type,
            "description": row.description, "price": row.price,
            "pricing_mode": row.pricing_mode or "per_person",
            "provider_type": row.provider_type or "own", "provider_name": row.provider_name,
            "agency_commission_per_person": row.agency_commission_per_person or 0,
            "affiliate_commission_type": row.affiliate_commission_type or "percentage",
            "affiliate_commission_value": row.affiliate_commission_value or 0,
            "partner_cost_per_person": row.partner_cost_per_person,
            "passage_price": row.passage_price,
            "transfer_price": row.transfer_price,
            "attraction_price": row.attraction_price,
            "passage_qr_payload": row.passage_qr_payload,
            "duration_minutes": row.duration_minutes,
            "capacity_per_day": row.capacity_per_day, "photos": photos,
            "questionnaire": questionnaire, "itinerary": itinerary,
            "boarding_instructions": row.boarding_instructions,
            "max_discount_percent": row.max_discount_percent,
            "is_active": row.is_active,
            "fleet_id": row.fleet_id, "fleet_ids": fleet_ids,
            "fuel_liters_per_trip": row.fuel_liters_per_trip,
            "crew_capacity": row.crew_capacity,
            "reservation_fee_mode": row.reservation_fee_mode,
            "reservation_fee_value": row.reservation_fee_value}


def _departure_payload(
    row: TourismDeparture,
    remaining: int | None = None,
    fleet: TourismFleetItem | None = None,
) -> dict:
    return {
        "id": row.id, "unit_id": row.unit_id, "offer_id": row.offer_id,
        "fleet_id": row.fleet_id, "departure_at": row.departure_at.isoformat(),
        "operator_id": row.operator_id,
        "departure_number": row.departure_number or row.id[:8].upper(),
        "capacity": row.capacity, "remaining": remaining,
        "status": row.status, "notes": row.notes,
        "fleet_name": fleet.name if fleet else None,
        "fleet_ownership_type": fleet.ownership_type if fleet else None,
        "fleet_partner_name": fleet.partner_name if fleet else None,
    }


def _fleet_payload(row: TourismFleetItem) -> dict:
    return {"id": row.id, "unit_id": row.unit_id, "transport_mode": row.transport_mode,
            "category": row.category, "name": row.name,
            "ownership_type": row.ownership_type, "partner_name": row.partner_name,
            "partner_contact": row.partner_contact, "serial_number": row.serial_number,
            "registration_number": row.registration_number,
            "passenger_capacity": row.passenger_capacity, "crew_capacity": row.crew_capacity,
            "fuel_capacity_liters": row.fuel_capacity_liters, "engine_brand": row.engine_brand,
            "engine_model": row.engine_model, "manual_url": row.manual_url,
            "document_url": row.document_url, "is_active": row.is_active}


def _inventory_payload(row: TourismInventoryItem) -> dict:
    return {"id": row.id, "unit_id": row.unit_id, "name": row.name, "unit": row.unit,
            "quantity": row.quantity, "minimum_quantity": row.minimum_quantity,
            "is_active": row.is_active, "low_stock": row.quantity <= row.minimum_quantity}


def _participant_payload(row: TourismReservationParticipant) -> dict:
    return {
        "id": row.id, "name": row.name, "birth_date": row.birth_date.isoformat() if row.birth_date else None,
        "cpf": row.cpf, "phone": row.phone, "payment_amount": row.payment_amount,
        "email": row.email,
        "life_vest_requested": row.life_vest_requested,
        "payment_status": row.payment_status, "seller_id": row.seller_id,
        "affiliate_code": row.affiliate_code, "promotion_code": row.promotion_code,
        "checkin_code": row.checkin_code,
        "checked_in_at": row.checked_in_at.isoformat() if row.checked_in_at else None,
    }


def _payment_intent_payload(row: TourismPaymentIntent) -> dict:
    return {
        "id": row.id,
        "status": row.status,
        "is_simulated": row.provider == "mock",
        "provider": row.provider,
        "method": row.method,
        "amount": row.amount,
        "currency": row.currency,
        "external_reference": row.external_reference,
        "transaction_reference": row.transaction_reference,
        "qr_code": row.qr_code,
        "checkout_url": row.checkout_url,
        "reservation_id": row.reservation_id,
    }


def _reservation_split(offer: TourismOffer, amount: float, party_size: int) -> tuple[float, float]:
    """Return ``(provider_payout, agency_margin)`` for a reservation.

    ``offer.price`` is the published sale price. For a partner-executed
    offer, the configured per-person agency commission is the agency margin;
    the remaining published amount is the provider payout. For an own offer
    the whole sale belongs to the agency.
    """
    sale_amount = round(max(0, amount), 2)
    if (offer.provider_type or "own") == "own":
        return 0.0, sale_amount
    unit_multiplier = party_size if (offer.pricing_mode or "per_person") == "per_person" else 1
    provider_per_unit = max(
        0.0, (offer.price or 0) - (offer.agency_commission_per_person or 0)
    )
    provider_amount = round(min(sale_amount, provider_per_unit * unit_multiplier), 2)
    return provider_amount, round(max(0, sale_amount - provider_amount), 2)


def _commission_for_base(kind: str, value: float, base: float) -> float:
    """Calculate a fixed or percentage commission without changing fixed fees."""
    if kind == "fixed":
        return round(max(0, value), 2)
    return round(max(0, base) * max(0, value) / 100, 2)


def _reservation_commissions(
    offer: TourismOffer,
    unit: TourismUnit,
    amount: float,
    party_size: int,
    *,
    seller_id: str | None,
    affiliate_code: str | None,
) -> tuple[float, float, float, float]:
    """Return provider payout, agency margin, affiliate and operator values.

    Percentage commissions for partner offers are based on the agency margin,
    never on the amount that is owed to the external provider. Fixed
    commissions remain the configured fixed amount. Own offers use the full
    sale as the commission base.
    """
    provider_amount, agency_amount = _reservation_split(offer, amount, party_size)
    commission_base = agency_amount
    affiliate_type = offer.affiliate_commission_type or unit.affiliate_commission_type
    affiliate_value = offer.affiliate_commission_value
    # Existing offers created before per-offer commissions were introduced
    # keep using the unit default until the manager edits them.
    if not affiliate_value:
        affiliate_type = unit.affiliate_commission_type
        affiliate_value = unit.affiliate_commission_value
    affiliate_amount = (
        _commission_for_base(affiliate_type, affiliate_value, commission_base)
        if affiliate_code else 0.0
    )
    operator_amount = (
        _commission_for_base(unit.operator_commission_type, unit.operator_commission_value, commission_base)
        if seller_id else 0.0
    )
    return provider_amount, agency_amount, affiliate_amount, operator_amount


def _set_financial_recognition(reservation: TourismReservation, *, app_payment_confirmed: bool) -> None:
    """Snapshot the amount that belongs in the partner financial report.

    Manual/establishment payments remain gross until the app payment provider
    is active. A provider-confirmed app payment recognizes only the agency
    margin for partner-executed offers (or the full own-offer sale).
    """
    if app_payment_confirmed:
        reservation.financial_received_amount = round(
            reservation.agency_commission_amount if reservation.provider_payout_amount > 0
            else reservation.agreed_amount,
            2,
        )
        reservation.financial_recognition_mode = "app_margin" if reservation.provider_payout_amount > 0 else "app_own_sale"
    else:
        reservation.financial_received_amount = round(reservation.amount_paid or 0, 2)
        reservation.financial_recognition_mode = "manual_gross"


async def _create_tourism_payment_intent(
    db: AsyncSession,
    reservation: TourismReservation,
    *,
    method: str,
    amount: float | None = None,
    transaction_reference: str | None = None,
) -> TourismPaymentIntent:
    """Register a chosen method without creating/confirming a charge.

    The endpoint name is retained for Flutter compatibility.  Until Mercado
    Pago is connected, this record is an auditable *payment preference*, not a
    checkout, PIX charge, payment link or approval.
    """
    pending_amount = round(max(0, (reservation.agreed_amount or 0) - (reservation.amount_paid or 0)), 2)
    requested_amount = round(amount if amount is not None else pending_amount, 2)
    if requested_amount <= 0 or requested_amount > pending_amount:
        raise HTTPException(status_code=422, detail="Valor de pagamento inválido para esta reserva")
    reference = f"tourism:{reservation.id}:{secrets.token_hex(8)}"
    row = TourismPaymentIntent(
        reservation_id=reservation.id,
        tenant_id=reservation.tenant_id,
        provider="manual_registration",
        status="payment_method_registered",
        method=method,
        amount=requested_amount,
        external_reference=reference,
        transaction_reference=transaction_reference.strip() if transaction_reference else None,
        qr_code=None,
        checkout_url=None,
    )
    db.add(row)
    await db.flush()
    return row


@router.post("/payment-intents/{intent_id}/proof")
async def upload_payment_proof(
    intent_id: str,
    file: UploadFile = File(...),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Store a manual-payment proof for review; it never confirms payment."""
    intent = await db.scalar(select(TourismPaymentIntent).where(
        TourismPaymentIntent.id == intent_id,
        TourismPaymentIntent.deleted_at.is_(None),
    ))
    if intent is None:
        raise HTTPException(status_code=404, detail="Intenção de pagamento não encontrada")
    reservation = await db.get(TourismReservation, intent.reservation_id)
    if reservation is None:
        raise HTTPException(status_code=404, detail="Reserva não encontrada")
    if current_user.role == UserRoleEnum.CUSTOMER:
        if reservation.customer_user_id != current_user.id:
            raise HTTPException(status_code=403, detail="Pagamento não pertence ao usuário")
    elif current_user.role != UserRoleEnum.SUPER_ADMIN:
        await _unit_for_user(db, reservation.unit_id, current_user)

    allowed = {"image/jpeg": ".jpg", "image/png": ".png", "application/pdf": ".pdf"}
    extension = allowed.get(file.content_type or "")
    if extension is None:
        raise HTTPException(status_code=422, detail="Envie comprovante em JPG, PNG ou PDF")
    content = await file.read()
    if not content or len(content) > 10 * 1024 * 1024:
        raise HTTPException(status_code=422, detail="O comprovante deve ter até 10 MB")
    folder = Path("/app/storage/tourism_payment_proofs") / reservation.id
    folder.mkdir(parents=True, exist_ok=True)
    filename = f"{intent.id}-{secrets.token_hex(6)}{extension}"
    (folder / filename).write_bytes(content)
    intent.proof_url = f"/storage/tourism_payment_proofs/{reservation.id}/{filename}"
    reservation.payment_proof_url = intent.proof_url
    await db.commit()
    return {
        "intent_id": intent.id,
        "proof_url": intent.proof_url,
        "status": intent.status,
        "message": "Comprovante recebido e aguardando validação.",
    }


def _reservation_payload(
    row: TourismReservation,
    offer: TourismOffer | None = None,
    customer: User | None = None,
    participants: list[TourismReservationParticipant] | None = None,
    departure: TourismDeparture | None = None,
    fleet: TourismFleetItem | None = None,
) -> dict:
    answers = json.loads(row.answers or "{}")
    payment_state = "paid" if row.payment_status == "paid" else ("partial" if row.payment_mode == "partial" else "pending")
    reservation_fee_paid = (
        row.reservation_fee_amount <= 0 and row.payment_status in {"paid", "waived"}
    ) or (
        row.reservation_fee_amount > 0
        and row.amount_paid >= row.reservation_fee_amount
    )
    passengers = [_participant_payload(item) for item in participants] if participants is not None else []
    if not passengers:
        for passenger in answers.get("passengers", []):
            item = dict(passenger) if isinstance(passenger, dict) else {"name": str(passenger)}
            item.setdefault("payment_status", payment_state)
            passengers.append(item)
    return {"id": row.id, "unit_id": row.unit_id, "offer_id": row.offer_id,
            "customer_user_id": row.customer_user_id,
            "scheduled_date": row.scheduled_date.isoformat(),
            "departure_id": row.departure_id,
            "departure_number": (
                departure.departure_number if departure else None
            ),
            "fleet_name": fleet.name if fleet else None,
            "party_size": row.party_size, "answers": answers,
            "agreed_amount": row.agreed_amount, "payment_mode": row.payment_mode,
            "payment_status": row.payment_status, "status": row.status,
            "amount_paid": row.amount_paid, "reservation_fee_amount": row.reservation_fee_amount,
            "reservation_fee_paid": reservation_fee_paid,
            "reservation_state": "reservation" if reservation_fee_paid else "pre_reservation",
            "payment_proof_url": row.payment_proof_url,
            "reservation_number": row.reservation_number or row.id[:8].upper(),
            "fleet_id": row.fleet_id, "fuel_liters_used": row.fuel_liters_used,
            "affiliate_code": row.affiliate_code,
            "affiliate_link_id": row.affiliate_link_id,
            "affiliate_commission_amount": row.affiliate_commission_amount,
            "operator_commission_amount": row.operator_commission_amount,
            "provider_payout_amount": row.provider_payout_amount,
            "agency_commission_amount": row.agency_commission_amount,
            "passengers": passengers,
            "checkin_at": row.checkin_at.isoformat() if row.checkin_at else None,
            "customer_name": customer.name if customer else None,
            "offer_name": offer.name if offer else None,
            "created_at": row.created_at.isoformat()}


def _normalized_participants(
    raw_passengers: list[dict],
    party_size: int,
    customer: User | None,
    require_primary_contact: bool = False,
) -> list[dict]:
    """Validate the people entered by staff without exposing an implicit JSON contract."""
    passengers = [item for item in raw_passengers if isinstance(item, dict)]
    if passengers and len(passengers) != party_size:
        raise HTTPException(status_code=422, detail="A quantidade de passageiros não corresponde à reserva")
    if not passengers:
        holder_name = getattr(customer, "name", None) or "Passageiro"
        passengers = [{"name": holder_name, "cpf": getattr(customer, "cpf", None)}]
        passengers.extend({"name": f"Passageiro {index + 1}"} for index in range(1, party_size))
    normalized = []
    seen_cpfs: set[str] = set()
    for index, item in enumerate(passengers, start=1):
        name = str(item.get("name") or "").strip()
        words = [word for word in re.split(r"\s+", name) if word]
        if len(name) < 3 or len(name) > 160 or len(words) < 2 or not re.fullmatch(r"[A-Za-zÀ-ÖØ-öø-ÿ' -]+", name):
            raise HTTPException(status_code=422, detail=f"Informe o nome completo válido do passageiro {index}")
        cpf = "".join(ch for ch in str(item.get("cpf") or "") if ch.isdigit())
        if cpf and not _is_valid_cpf(cpf):
            raise HTTPException(status_code=422, detail=f"CPF inválido para {name}")
        if cpf and cpf in seen_cpfs:
            raise HTTPException(
                status_code=422,
                detail="O mesmo CPF não pode ser incluído duas vezes na mesma reserva",
            )
        if cpf:
            seen_cpfs.add(cpf)
        birth_date: date | None = None
        raw_birth_date = str(item.get("birth_date") or "").strip()
        if raw_birth_date:
            try:
                birth_date = date.fromisoformat(raw_birth_date.replace("/", "-"))
            except ValueError:
                # The Flutter form accepts dd/mm/yyyy; normalize it here.
                try:
                    birth_date = datetime.strptime(raw_birth_date, "%d/%m/%Y").date()
                except ValueError as exc:
                    raise HTTPException(status_code=422, detail=f"Data de nascimento inválida para {name}") from exc
        raw_phone = str(item.get("phone") or "").strip()
        phone = "".join(ch for ch in raw_phone if ch.isdigit())
        if phone and not (10 <= len(phone) <= 13):
            raise HTTPException(status_code=422, detail=f"Telefone inválido para {name}")
        email = str(item.get("email") or "").strip().lower()
        if email and not re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+", email):
            raise HTTPException(status_code=422, detail=f"E-mail inválido para {name}")
        normalized.append({
            "name": name, "cpf": cpf or None, "birth_date": birth_date,
            "phone": phone or None, "email": email or None,
            "life_vest_requested": str(item.get("life_vest_requested", "")).strip().lower()
            in {"true", "1", "yes", "sim"},
        })
    if require_primary_contact and not normalized[0]["phone"]:
        raise HTTPException(status_code=422, detail="Informe o contato do primeiro passageiro")
    return normalized


def _is_valid_cpf(value: str) -> bool:
    """Validate CPF checksum without persisting or logging the document."""
    if len(value) != 11 or value == value[0] * 11:
        return False
    for length in (9, 10):
        total = sum(int(value[index]) * (length + 1 - index) for index in range(length))
        check = (total * 10) % 11
        if check == 10:
            check = 0
        if check != int(value[length]):
            return False
    return True


def _has_tourism_amount_permission(user: User) -> bool:
    if user.role != UserRoleEnum.OPERATOR:
        return True
    try:
        permissions = json.loads(user.permissions or "[]")
    except json.JSONDecodeError:
        permissions = []
    return "tourism.reservations.edit_amount" in permissions


async def _participants_for_reservations(db: AsyncSession, reservation_ids: list[str]) -> dict[str, list[TourismReservationParticipant]]:
    if not reservation_ids:
        return {}
    rows = (await db.scalars(select(TourismReservationParticipant).where(
        TourismReservationParticipant.reservation_id.in_(reservation_ids),
        TourismReservationParticipant.deleted_at.is_(None),
    ).order_by(TourismReservationParticipant.created_at, TourismReservationParticipant.id))).all()
    grouped: dict[str, list[TourismReservationParticipant]] = {reservation_id: [] for reservation_id in reservation_ids}
    for row in rows:
        grouped.setdefault(row.reservation_id, []).append(row)
    return grouped


def _assigned_tourism_units(user: User):
    return select(OperatorServiceAssignment.service_unit_id).where(
        OperatorServiceAssignment.operator_id == user.id,
        OperatorServiceAssignment.service_type.in_(["tourism", "tourism_company"]),
        OperatorServiceAssignment.deleted_at.is_(None),
    )


@router.get("/customers/lookup")
async def lookup_tourism_customer(
    cpf: str = Query(min_length=11, max_length=14),
    email: str | None = Query(default=None, max_length=255),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Look up the minimum customer projection used by staff reservation forms.

    The CPF is normalized for comparison and is never echoed in logs.  This
    endpoint is deliberately restricted to the partner's operator/manager and
    returns no password, token, commission or tenant internals.
    """
    if current_user.role not in {
        UserRoleEnum.OPERATOR,
        UserRoleEnum.PARTNER_MANAGER,
        UserRoleEnum.SUPER_ADMIN,
    }:
        raise HTTPException(status_code=403, detail="Perfil não pode consultar clientes")
    digits = "".join(ch for ch in cpf if ch.isdigit())
    if not _is_valid_cpf(digits):
        raise HTTPException(status_code=422, detail="CPF inválido")
    normalized_cpf = func.replace(func.replace(func.replace(User.cpf, ".", ""), "-", ""), " ", "")
    normalized_email = (email or "").strip().lower()
    stmt = select(User).where(
        User.role == UserRoleEnum.CUSTOMER,
        User.deleted_at.is_(None),
        or_(User.cpf == digits, normalized_cpf == digits, User.email == normalized_email if normalized_email else False),
    )
    # Customer accounts are global. A customer may reserve more than one
    # partner, so an operator must be able to find an existing customer even
    # when an older seed assigned a tenant_id. Only the exact CPF and the
    # minimal projection below are returned.
    customer = await db.scalar(stmt)
    if customer is None:
        return {"found": False, "customer": None}
    return {
        "found": True,
        "customer": {
            "id": customer.id,
            "name": customer.name,
            "cpf": customer.cpf,
            "email": customer.email,
            "phone": customer.phone,
        },
    }


async def _unit_for_user(db: AsyncSession, unit_id: str, user: User) -> TourismUnit:
    row = await db.scalar(select(TourismUnit).where(TourismUnit.id == unit_id, TourismUnit.is_active.is_(True)))
    if row is None or (user.role != UserRoleEnum.CUSTOMER and user.role != UserRoleEnum.SUPER_ADMIN and row.tenant_id != user.tenant_id):
        raise HTTPException(status_code=404, detail="Serviço turístico não encontrado")
    if user.role == UserRoleEnum.OPERATOR and not await db.scalar(_assigned_tourism_units(user).where(OperatorServiceAssignment.service_unit_id == unit_id)):
        raise HTTPException(403, "Operador sem acesso a esta unidade")
    return row


@router.get("/units")
async def list_units(city: str | None = Query(default=None), mine: bool = False, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    stmt = select(TourismUnit).where(TourismUnit.is_active.is_(True))
    if current_user.role in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR} and mine:
        stmt = stmt.where(TourismUnit.tenant_id == current_user.tenant_id)
    if mine and current_user.role == UserRoleEnum.OPERATOR:
        stmt = stmt.where(TourismUnit.id.in_(_assigned_tourism_units(current_user)))
    if city: stmt = stmt.where(func.lower(TourismUnit.city) == city.strip().lower())
    return [_unit_payload(row) for row in (await db.scalars(stmt.order_by(TourismUnit.name))).all()]


@router.post("/units", status_code=201)
async def create_unit(data: UnitCreate, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN} or not current_user.tenant_id:
        raise HTTPException(status_code=403, detail="Somente o gestor pode cadastrar o serviço turístico")
    if data.reservation_fee_mode == "percentage" and data.reservation_fee_value > 100:
        raise HTTPException(status_code=422, detail="A taxa percentual não pode exceder 100%")
    payload = data.model_dump()
    payload["unit_kind"] = "branch" if payload.get("parent_unit_id") else "matrix"
    payload["operating_hours"] = json.dumps(payload.get("operating_hours") or {})
    row = TourismUnit(tenant_id=current_user.tenant_id, **payload); db.add(row); await db.commit(); await db.refresh(row)
    return _unit_payload(row)


@router.put("/units/{unit_id}/commissions")
async def configure_commissions(
    unit_id: str,
    data: CommissionConfig,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    unit = await _unit_for_user(db, unit_id, current_user)
    if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN} or unit.tenant_id != current_user.tenant_id:
        raise HTTPException(status_code=403, detail="Somente o gestor pode configurar comissões")
    if data.affiliate_commission_type == "percentage" and data.affiliate_commission_value > 100:
        raise HTTPException(status_code=422, detail="A comissão do afiliado não pode exceder 100%")
    if data.operator_commission_type == "percentage" and data.operator_commission_value > 100:
        raise HTTPException(status_code=422, detail="A comissão do operador não pode exceder 100%")
    for key, value in data.model_dump().items():
        setattr(unit, key, value)
    await db.commit()
    await db.refresh(unit)
    return _unit_payload(unit)


@router.put("/units/{unit_id}")
async def update_unit(
    unit_id: str,
    data: UnitUpdate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Update the common service settings shared by every tourism unit."""
    unit = await _unit_for_user(db, unit_id, current_user)
    if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN}:
        raise HTTPException(status_code=403, detail="Somente o gestor pode editar o serviço")
    for key, value in data.model_dump(exclude_unset=True).items():
        if key == "operating_hours":
            value = json.dumps(value or {})
        setattr(unit, key, value)
    await db.commit()
    await db.refresh(unit)
    return _unit_payload(unit)


@router.put("/units/{unit_id}/reservation-policy")
async def configure_reservation_policy(
    unit_id: str,
    data: ReservationPolicyConfig,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Configure the minimum amount that guarantees a tourism reservation."""
    unit = await _unit_for_user(db, unit_id, current_user)
    if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN}:
        raise HTTPException(status_code=403, detail="Somente o gestor pode configurar a política de reservas")
    if data.reservation_fee_mode == "percentage" and data.reservation_fee_value > 100:
        raise HTTPException(status_code=422, detail="A taxa percentual não pode exceder 100%")
    unit.reservation_fee_mode = data.reservation_fee_mode
    unit.reservation_fee_value = data.reservation_fee_value
    unit.allow_operator_unpaid_confirmation = data.allow_operator_unpaid_confirmation
    await db.commit()
    await db.refresh(unit)
    return _unit_payload(unit)


@router.get("/units/{unit_id}/offers")
async def list_offers(unit_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    await _unit_for_user(db, unit_id, current_user)
    rows = await db.scalars(select(TourismOffer).where(TourismOffer.unit_id == unit_id, TourismOffer.is_active.is_(True)).order_by(TourismOffer.name))
    return [_offer_payload(row) for row in rows.all()]


@router.get("/offers/{offer_id}/affiliate-link")
async def affiliate_link(
    offer_id: str,
    affiliate_code: str = Query(min_length=2, max_length=40),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Create a shareable offer link preserving the referring affiliate code."""
    row = await db.scalar(select(TourismOffer).where(
        TourismOffer.id == offer_id,
        TourismOffer.is_active.is_(True),
    ))
    if row is None:
        raise HTTPException(status_code=404, detail="Passeio não encontrado")
    unit = await db.scalar(select(TourismUnit).where(
        TourismUnit.id == row.unit_id,
        TourismUnit.is_active.is_(True),
    ))
    if unit is None:
        raise HTTPException(status_code=404, detail="Serviço turístico não encontrado")
    if not unit.accepts_affiliates:
        raise HTTPException(status_code=409, detail="Este parceiro não aceita afiliados")
    if not current_user.tenant_id:
        raise HTTPException(status_code=403, detail="Apenas usuários afiliados podem gerar links")
    affiliate_profile = await db.scalar(select(PartnerProfile).where(
        PartnerProfile.tenant_id == current_user.tenant_id,
        PartnerProfile.service_type.in_(("tour_guide", "affiliate")),
        PartnerProfile.approval_status == "approved",
    ))
    if affiliate_profile is None:
        raise HTTPException(status_code=403, detail="Apenas usuários afiliados podem gerar links")
    code = affiliate_code.strip().upper()
    if affiliate_profile.affiliate_code and code != affiliate_profile.affiliate_code:
        raise HTTPException(status_code=403, detail="Código de indicação não pertence ao afiliado")
    referral = await db.scalar(select(AffiliateServiceLink).where(
        AffiliateServiceLink.service_type == "tourism_company",
        AffiliateServiceLink.service_unit_id == row.unit_id,
        AffiliateServiceLink.partner_tenant_id == unit.tenant_id,
        AffiliateServiceLink.status == "approved",
        AffiliateServiceLink.deleted_at.is_(None),
        AffiliateServiceLink.affiliate_user_id == current_user.id,
    ))
    ref_query = f"&ref_link={urllib.parse.quote(referral.id)}" if referral else ""
    link = f"https://app.servicehub.test/tourism/{row.id}?affiliate={urllib.parse.quote(code)}{ref_query}"
    message = (
        f"Olá! Fui indicado pelo afiliado {code}. Tenho interesse no passeio "
        f"{row.name}. Link para detalhes: {link}"
    )
    phone = ''.join(ch for ch in (unit.whatsapp_phone or '') if ch.isdigit())
    return {
        "offer_id": row.id,
        "affiliate_code": code,
        "ref_link": referral.id if referral else None,
        "link": link,
        "whatsapp_url": f"https://wa.me/{phone}?text={urllib.parse.quote(message)}" if phone else None,
        "message": message,
    }


@router.get("/units/{unit_id}/fleet")
async def list_fleet(unit_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    await _unit_for_user(db, unit_id, current_user)
    rows = await db.scalars(select(TourismFleetItem).where(
        TourismFleetItem.unit_id == unit_id, TourismFleetItem.is_active.is_(True)
    ).order_by(TourismFleetItem.name))
    return [_fleet_payload(row) for row in rows.all()]


@router.post("/fleet", status_code=201)
async def create_fleet_item(data: FleetCreate, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    unit = await _unit_for_user(db, data.unit_id, current_user)
    if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN} or unit.tenant_id != current_user.tenant_id:
        raise HTTPException(status_code=403, detail="Somente o gestor pode cadastrar a frota")
    if data.ownership_type == "partner" and not (data.partner_name or "").strip():
        raise HTTPException(status_code=422, detail="Informe o parceiro responsável pelo veículo")
    row = TourismFleetItem(tenant_id=unit.tenant_id, **data.model_dump())
    db.add(row); await db.commit(); await db.refresh(row)
    return _fleet_payload(row)


@router.get("/units/{unit_id}/inventory")
async def list_inventory(unit_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR, UserRoleEnum.SUPER_ADMIN}:
        raise HTTPException(status_code=403, detail="Estoque disponível apenas para a equipe do parceiro")
    await _unit_for_user(db, unit_id, current_user)
    rows = await db.scalars(select(TourismInventoryItem).where(
        TourismInventoryItem.unit_id == unit_id, TourismInventoryItem.is_active.is_(True)
    ).order_by(TourismInventoryItem.name))
    return [_inventory_payload(row) for row in rows.all()]


@router.post("/inventory", status_code=201)
async def create_inventory_item(data: InventoryCreate, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    unit = await _unit_for_user(db, data.unit_id, current_user)
    if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN} or unit.tenant_id != current_user.tenant_id:
        raise HTTPException(status_code=403, detail="Somente o gestor pode cadastrar o estoque")
    row = TourismInventoryItem(tenant_id=unit.tenant_id, **data.model_dump())
    db.add(row); await db.commit(); await db.refresh(row)
    return _inventory_payload(row)


@router.post("/fleet/{fleet_id}/fuel", status_code=201)
async def register_fuel(fleet_id: str, data: FuelLogCreate, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    fleet = await db.scalar(select(TourismFleetItem).where(TourismFleetItem.id == fleet_id, TourismFleetItem.is_active.is_(True)))
    if fleet is None or data.fleet_id != fleet_id:
        raise HTTPException(status_code=404, detail="Embarcação não encontrada")
    unit = await _unit_for_user(db, fleet.unit_id, current_user)
    if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR, UserRoleEnum.SUPER_ADMIN} or unit.tenant_id != current_user.tenant_id:
        raise HTTPException(status_code=403, detail="Sem permissão para registrar abastecimento")
    if fleet.fuel_capacity_liters and data.liters > fleet.fuel_capacity_liters:
        raise HTTPException(status_code=422, detail="Quantidade acima da capacidade do tanque")
    row = TourismFuelLog(tenant_id=unit.tenant_id, unit_id=unit.id, recorded_by_id=current_user.id, **data.model_dump())
    db.add(row)
    inventory = await db.scalar(select(TourismInventoryItem).where(
        TourismInventoryItem.unit_id == unit.id, TourismInventoryItem.name.ilike("%gasolina%"),
        TourismInventoryItem.is_active.is_(True)
    ))
    if inventory is not None:
        inventory.quantity = max(0, inventory.quantity - data.liters)
    await db.commit(); await db.refresh(row)
    await PushService.notify_tenant_staff(
        db,
        row.tenant_id,
        "Nova reserva recebida",
        f"O passeio {offer.name} recebeu uma nova reserva.",
        data={"reservation_id": row.id, "service_type": "tourism_company"},
        exclude_user_id=current_user.id,
    )
    await db.commit()
    return {"id": row.id, "fleet_id": row.fleet_id, "liters": row.liters,
            "cost": row.cost, "inventory_remaining": inventory.quantity if inventory else None}


@router.get("/offers/{offer_id}/availability")
async def offer_availability(
    offer_id: str,
    month: int = Query(ge=1, le=12),
    year: int = Query(ge=2020, le=2100),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Return capacity by day so the client can distinguish closed dates."""
    offer = await db.scalar(select(TourismOffer).where(TourismOffer.id == offer_id, TourismOffer.is_active.is_(True)))
    if offer is None:
        raise HTTPException(status_code=404, detail="Passeio não encontrado")
    await _unit_for_user(db, offer.unit_id, current_user)
    rows = await db.execute(select(TourismReservation.scheduled_date, func.coalesce(func.sum(TourismReservation.party_size), 0)).where(
        TourismReservation.offer_id == offer_id,
        func.extract("month", TourismReservation.scheduled_date) == month,
        func.extract("year", TourismReservation.scheduled_date) == year,
        TourismReservation.status.in_(["pending_whatsapp", "pending_payment", "confirmed", "checked_in", "completed"]),
    ).group_by(TourismReservation.scheduled_date))
    return {date.isoformat(): max(0, offer.capacity_per_day - int(used)) for date, used in rows.all()}


@router.post("/offers", status_code=201)
async def create_offer(data: OfferCreate, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    unit = await _unit_for_user(db, data.unit_id, current_user)
    if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN} or unit.tenant_id != current_user.tenant_id:
        raise HTTPException(status_code=403, detail="Somente o gestor pode cadastrar passeios")
    if data.reservation_fee_mode == "percentage" and data.reservation_fee_value > 100:
        raise HTTPException(status_code=422, detail="A taxa percentual não pode exceder 100%")
    if data.affiliate_commission_type == "percentage" and data.affiliate_commission_value > 100:
        raise HTTPException(status_code=422, detail="A comissão percentual do afiliado não pode exceder 100%")
    provider_name = (data.provider_name or "").strip() or None
    if data.provider_type == "partner" and not provider_name:
        raise HTTPException(status_code=422, detail="Informe o parceiro que executará o passeio")
    if data.provider_type == "partner" and data.agency_commission_per_person is None and data.partner_cost_per_person is None:
        raise HTTPException(status_code=422, detail="Informe o custo do parceiro ou a comissão da agência por pessoa")
    if data.partner_cost_per_person is not None and data.partner_cost_per_person > data.price:
        raise HTTPException(status_code=422, detail="O custo do parceiro não pode superar o preço de venda")
    # The agency commission is configurable for both own and partner offers.
    # For backwards compatibility, an omitted value on an own offer keeps the
    # historical behaviour (the full amount belongs to the agency).
    agency_commission = (
        data.price
        if data.provider_type == "own" and data.agency_commission_per_person is None
        else (
            data.agency_commission_per_person
            if data.agency_commission_per_person is not None
            else max(0, data.price - (data.partner_cost_per_person or 0))
        )
    )
    if agency_commission > data.price:
        raise HTTPException(status_code=422, detail="A comissão da agência não pode superar o preço do passeio")
    fleet_ids = list(dict.fromkeys([*data.fleet_ids, *([data.fleet_id] if data.fleet_id else [])]))
    if fleet_ids:
        matching_rows = list((await db.scalars(select(TourismFleetItem).where(
            TourismFleetItem.id.in_(fleet_ids), TourismFleetItem.unit_id == unit.id,
            TourismFleetItem.is_active.is_(True)
        ))).all())
        if len(matching_rows) != len(fleet_ids):
            raise HTTPException(status_code=422, detail="Um ou mais veículos não pertencem a esta agência")
        # A tour day has one capacity per selected transport. This prevents a
        # manually typed capacity from exceeding the actual fleet allocation.
        derived_capacity = sum(max(0, int(item.passenger_capacity or 0)) for item in matching_rows)
    else:
        if data.capacity_per_day is None:
            raise HTTPException(status_code=422, detail="Informe a quantidade de vagas quando não houver transporte")
        derived_capacity = data.capacity_per_day
    itinerary = []
    for index, item in enumerate(data.itinerary, start=1):
        label = str(item.get("label") or item.get("name") or "").strip() if isinstance(item, dict) else ""
        address = str(item.get("address") or "").strip() if isinstance(item, dict) else ""
        if not label:
            raise HTTPException(status_code=422, detail=f"Informe a etapa {index} do itinerário")
        itinerary.append({
            "label": label,
            "name": label,
            "address": address,
            "estimated_minutes": max(0, int(item.get("estimated_minutes") or 0)),
        })
    row = TourismOffer(unit_id=unit.id, name=data.name.strip(), offer_type=data.offer_type.strip(), description=data.description,
                       price=data.price, pricing_mode=data.pricing_mode,
                       provider_type=data.provider_type, provider_name=provider_name,
                       agency_commission_per_person=agency_commission,
                       affiliate_commission_type=data.affiliate_commission_type,
                       affiliate_commission_value=data.affiliate_commission_value,
                       partner_cost_per_person=data.partner_cost_per_person,
                       passage_price=data.passage_price,
                       transfer_price=data.transfer_price,
                       attraction_price=data.attraction_price,
                       passage_qr_payload=data.passage_qr_payload,
                       duration_minutes=data.duration_minutes,
                       capacity_per_day=max(1, derived_capacity), photos=json.dumps(data.photos),
                       questionnaire=json.dumps(data.questionnaire), itinerary=json.dumps(itinerary),
                       boarding_instructions=(data.boarding_instructions or "").strip() or None,
                       max_discount_percent=data.max_discount_percent,
                       fleet_id=fleet_ids[0] if fleet_ids else None,
                       fleet_ids=json.dumps(fleet_ids),
                       fuel_liters_per_trip=data.fuel_liters_per_trip,
                       crew_capacity=data.crew_capacity,
                       reservation_fee_mode=data.reservation_fee_mode,
                       reservation_fee_value=data.reservation_fee_value)
    db.add(row); await db.commit(); await db.refresh(row); return _offer_payload(row)


@router.post("/offers/{offer_id}/clone", status_code=201)
async def clone_offer(
    offer_id: str,
    data: OfferCloneRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Clone a tour while forcing the manager to choose another transport."""
    if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN}:
        raise HTTPException(status_code=403, detail="Somente o gestor pode duplicar passeios")
    source = await db.scalar(select(TourismOffer).where(
        TourismOffer.id == offer_id, TourismOffer.is_active.is_(True)
    ))
    if source is None:
        raise HTTPException(status_code=404, detail="Passeio não encontrado")
    unit = await _unit_for_user(db, source.unit_id, current_user)
    selected_ids = list(dict.fromkeys(data.fleet_ids))
    source_ids = set(json.loads(source.fleet_ids or "[]"))
    if source.fleet_id:
        source_ids.add(source.fleet_id)
    if not selected_ids or set(selected_ids) == source_ids:
        raise HTTPException(status_code=422, detail="Selecione outro meio de transporte para o passeio clonado")
    fleet_rows = list((await db.scalars(select(TourismFleetItem).where(
        TourismFleetItem.id.in_(selected_ids),
        TourismFleetItem.unit_id == unit.id,
        TourismFleetItem.is_active.is_(True),
    ))).all())
    if len(fleet_rows) != len(selected_ids):
        raise HTTPException(status_code=422, detail="Um ou mais transportes não pertencem a este serviço")
    capacity = sum(max(0, int(item.passenger_capacity or 0)) for item in fleet_rows)
    row = TourismOffer(
        unit_id=source.unit_id,
        name=(data.name or f"{source.name} (cópia)").strip(),
        offer_type=source.offer_type,
        description=source.description,
        price=source.price,
        pricing_mode=source.pricing_mode or "per_person",
        provider_type=source.provider_type,
        provider_name=source.provider_name,
        agency_commission_per_person=source.agency_commission_per_person,
        affiliate_commission_type=source.affiliate_commission_type,
        affiliate_commission_value=source.affiliate_commission_value,
        partner_cost_per_person=source.partner_cost_per_person,
        passage_price=source.passage_price,
        transfer_price=source.transfer_price,
        attraction_price=source.attraction_price,
        passage_qr_payload=source.passage_qr_payload,
        duration_minutes=source.duration_minutes,
        capacity_per_day=max(1, capacity),
        photos=source.photos,
        questionnaire=source.questionnaire,
        itinerary=source.itinerary,
        boarding_instructions=source.boarding_instructions,
        max_discount_percent=source.max_discount_percent,
        fleet_id=selected_ids[0],
        fleet_ids=json.dumps(selected_ids),
        fuel_liters_per_trip=source.fuel_liters_per_trip,
        crew_capacity=source.crew_capacity,
    )
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return _offer_payload(row)


@router.get("/offers/{offer_id}/departures")
async def list_departures(
    offer_id: str,
    start: date | None = None,
    end: date | None = None,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    offer = await db.scalar(select(TourismOffer).where(TourismOffer.id == offer_id, TourismOffer.is_active.is_(True)))
    if offer is None:
        raise HTTPException(status_code=404, detail="Passeio não encontrado")
    unit = await _unit_for_user(db, offer.unit_id, current_user)
    stmt = select(TourismDeparture).where(
        TourismDeparture.offer_id == offer.id,
        TourismDeparture.unit_id == unit.id,
        TourismDeparture.status == "open",
        TourismDeparture.deleted_at.is_(None),
    )
    if start:
        stmt = stmt.where(TourismDeparture.departure_at >= datetime.combine(start, datetime.min.time()))
    if end:
        stmt = stmt.where(TourismDeparture.departure_at < datetime.combine(end, datetime.max.time()))
    rows = (await db.scalars(stmt.order_by(TourismDeparture.departure_at))).all()
    if not rows:
        return []
    used_rows = await db.execute(select(
        TourismReservation.departure_id, func.coalesce(func.sum(TourismReservation.party_size), 0),
    ).where(
        TourismReservation.departure_id.in_([row.id for row in rows]),
        TourismReservation.status.in_(["pending_whatsapp", "pending_payment", "confirmed", "checked_in", "completed"]),
    ).group_by(TourismReservation.departure_id))
    used = {departure_id: int(count) for departure_id, count in used_rows.all()}
    fleet_ids = [row.fleet_id for row in rows if row.fleet_id]
    fleet_rows = (await db.scalars(select(TourismFleetItem).where(TourismFleetItem.id.in_(fleet_ids)))).all() if fleet_ids else []
    fleets = {fleet.id: fleet for fleet in fleet_rows}
    return [
        _departure_payload(
            row, max(0, row.capacity - used.get(row.id, 0)), fleets.get(row.fleet_id)
        )
        for row in rows
    ]


@router.post("/departures", status_code=201)
async def create_departure(data: DepartureCreate, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    offer = await db.scalar(select(TourismOffer).where(TourismOffer.id == data.offer_id, TourismOffer.is_active.is_(True)))
    if offer is None:
        raise HTTPException(status_code=404, detail="Passeio não encontrado")
    unit = await _unit_for_user(db, offer.unit_id, current_user)
    if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN}:
        raise HTTPException(status_code=403, detail="Somente o gestor pode criar saídas")
    if data.operator_id:
        operator = await db.scalar(select(User).where(
            User.id == data.operator_id,
            User.tenant_id == unit.tenant_id,
            User.role == UserRoleEnum.OPERATOR,
            User.is_active.is_(True),
            User.deleted_at.is_(None),
        ))
        if operator is None:
            raise HTTPException(status_code=422, detail="Operador responsável não pertence à agência")
        assignment = await db.scalar(select(OperatorServiceAssignment.id).where(
            OperatorServiceAssignment.operator_id == operator.id,
            OperatorServiceAssignment.service_unit_id == unit.id,
            OperatorServiceAssignment.service_type.in_(["tourism", "tourism_company"]),
            OperatorServiceAssignment.deleted_at.is_(None),
        ))
        if assignment is None:
            raise HTTPException(status_code=422, detail="Operador não está autorizado para esta unidade")
    fleet_id = data.fleet_id or offer.fleet_id
    try:
        allowed_fleet_ids = json.loads(offer.fleet_ids or "[]")
    except json.JSONDecodeError:
        allowed_fleet_ids = []
    if not allowed_fleet_ids and offer.fleet_id:
        allowed_fleet_ids = [offer.fleet_id]
    if allowed_fleet_ids and fleet_id not in allowed_fleet_ids:
        raise HTTPException(status_code=422, detail="Veículo não está autorizado para este passeio")
    if fleet_id:
        fleet = await db.scalar(select(TourismFleetItem).where(
            TourismFleetItem.id == fleet_id,
            TourismFleetItem.unit_id == unit.id,
            TourismFleetItem.is_active.is_(True),
        ))
        if fleet is None:
            raise HTTPException(status_code=422, detail="Veículo não pertence a esta agência")
        if data.capacity > fleet.passenger_capacity:
            raise HTTPException(status_code=422, detail="Capacidade superior à lotação do veículo")
    row = TourismDeparture(
        unit_id=unit.id, offer_id=offer.id, fleet_id=fleet_id,
        operator_id=data.operator_id, departure_at=data.departure_at,
        capacity=data.capacity, notes=data.notes,
        departure_number=f"PS-{data.departure_at.strftime('%Y%m%d')}-{secrets.token_hex(3).upper()}",
    )
    db.add(row); await db.commit(); await db.refresh(row)
    return _departure_payload(row, row.capacity, fleet if fleet_id else None)


async def _departure_for_operation(
    departure_id: str, db: AsyncSession, user: User
) -> tuple[TourismDeparture, TourismUnit, TourismOffer]:
    """Load one departure and enforce the operational scope.

    Managers can supervise any departure in their tenant. An operator can only
    act on a departure explicitly assigned to them, preventing a staff member
    from boarding or finishing another crew's tour.
    """
    if user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR, UserRoleEnum.SUPER_ADMIN}:
        raise HTTPException(status_code=403, detail="Acesso exclusivo da equipe da agência")
    departure = await db.scalar(select(TourismDeparture).where(
        TourismDeparture.id == departure_id,
        TourismDeparture.deleted_at.is_(None),
    ))
    if departure is None:
        raise HTTPException(status_code=404, detail="Saída não encontrada")
    unit = await _unit_for_user(db, departure.unit_id, user)
    if user.role == UserRoleEnum.OPERATOR and departure.operator_id != user.id:
        raise HTTPException(status_code=403, detail="Este operador não está escalado para este passeio")
    offer = await db.scalar(select(TourismOffer).where(TourismOffer.id == departure.offer_id))
    if offer is None:
        raise HTTPException(status_code=404, detail="Passeio não encontrado")
    return departure, unit, offer


def _operation_payload(row: TourismVehicleCheckin | None) -> dict | None:
    if row is None:
        return None
    try:
        photos = json.loads(row.photo_urls or "[]")
    except json.JSONDecodeError:
        photos = []
    try:
        checklist = json.loads(row.checklist or "[]")
    except json.JSONDecodeError:
        checklist = []
    return {
        "id": row.id, "departure_id": row.departure_id, "fleet_id": row.fleet_id,
        "operator_id": row.operator_id, "photo_urls": photos, "checklist": checklist,
        "fuel_before_liters": row.fuel_before_liters,
        "fuel_refueled_liters": row.fuel_refueled_liters,
        "meter_reading": row.meter_reading, "notes": row.notes,
        "checked_in_at": row.checked_in_at.isoformat() if row.checked_in_at else None,
        "checked_out_at": row.checked_out_at.isoformat() if row.checked_out_at else None,
    }


@router.get("/departures/{departure_id}/operation")
async def departure_operation(
    departure_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    departure, unit, offer = await _departure_for_operation(departure_id, db, current_user)
    reservations = (await db.scalars(select(TourismReservation).where(
        TourismReservation.departure_id == departure.id,
        TourismReservation.status.in_(["pending_payment", "confirmed", "checked_in", "completed"]),
        TourismReservation.deleted_at.is_(None),
    ).order_by(TourismReservation.created_at))).all()
    participant_groups = await _participants_for_reservations(db, [row.id for row in reservations])
    operation = await db.scalar(select(TourismVehicleCheckin).where(
        TourismVehicleCheckin.departure_id == departure.id,
        TourismVehicleCheckin.deleted_at.is_(None),
    ))
    incidents = (await db.scalars(select(TourismOperationIncident).where(
        TourismOperationIncident.departure_id == departure.id,
        TourismOperationIncident.deleted_at.is_(None),
    ).order_by(TourismOperationIncident.created_at.desc()))).all()
    fleet = await db.get(TourismFleetItem, departure.fleet_id) if departure.fleet_id else None
    stops = (await db.scalars(select(TourismTripStop).where(
        TourismTripStop.offer_id == offer.id,
        TourismTripStop.trip_date == departure.departure_at.date(),
        TourismTripStop.deleted_at.is_(None),
    ).order_by(TourismTripStop.created_at, TourismTripStop.id))).all()
    participants = [
        _participant_payload(person)
        for reservation in reservations
        for person in participant_groups.get(reservation.id, [])
    ]
    return {
        "departure": _departure_payload(departure, fleet=fleet),
        "unit": _unit_payload(unit), "offer": _offer_payload(offer),
        "operation": _operation_payload(operation), "participants": participants,
        "reservations": [
            {
                "id": reservation.id,
                "reservation_number": reservation.reservation_number or reservation.id[:8].upper(),
                "party_size": reservation.party_size,
                "status": reservation.status,
                "payment_status": reservation.payment_status,
            }
            for reservation in reservations
            if reservation.status not in {"checked_in", "completed", "cancelled"}
        ],
        "participant_total": len(participants),
        "participant_checked_in": sum(1 for person in participants if person["checked_in_at"]),
        "incidents": [{
            "id": incident.id, "reservation_id": incident.reservation_id,
            "description": incident.description,
            "photo_urls": json.loads(incident.photo_urls or "[]"),
            "created_at": incident.created_at.isoformat(),
        } for incident in incidents],
        "progress_stops": [{
            "label": stop.label, "recorded_at": stop.created_at.isoformat(),
            "latitude": stop.latitude, "longitude": stop.longitude,
        } for stop in stops],
    }


@router.post("/departures/{departure_id}/vehicle-checkin", status_code=201)
async def register_vehicle_checkin(
    departure_id: str,
    data: VehicleCheckinCreate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    departure, unit, _ = await _departure_for_operation(departure_id, db, current_user)
    if not departure.fleet_id:
        raise HTTPException(status_code=422, detail="Defina o veículo desta saída antes do check-in")
    existing = await db.scalar(select(TourismVehicleCheckin).where(
        TourismVehicleCheckin.departure_id == departure.id,
        TourismVehicleCheckin.deleted_at.is_(None),
    ))
    if existing:
        raise HTTPException(status_code=409, detail="O check-in do veículo já foi registrado")
    row = TourismVehicleCheckin(
        departure_id=departure.id, tenant_id=unit.tenant_id, unit_id=unit.id,
        fleet_id=departure.fleet_id, operator_id=current_user.id,
        photo_urls=json.dumps(data.photo_urls), checklist=json.dumps(data.checklist),
        fuel_before_liters=data.fuel_before_liters,
        fuel_refueled_liters=data.fuel_refueled_liters,
        meter_reading=data.meter_reading, notes=data.notes,
        checked_in_at=datetime.now(timezone.utc),
    )
    db.add(row)
    await db.commit(); await db.refresh(row)
    return _operation_payload(row)


@router.post("/departures/{departure_id}/photos", status_code=201)
async def upload_operation_photo(
    departure_id: str,
    file: UploadFile = File(...),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _departure_for_operation(departure_id, db, current_user)
    if not (file.content_type or "").startswith("image/"):
        raise HTTPException(status_code=422, detail="Envie uma imagem válida")
    content = await file.read()
    if not content or len(content) > 12 * 1024 * 1024:
        raise HTTPException(status_code=422, detail="A foto deve ter até 12 MB")
    suffix = Path(file.filename or "photo.jpg").suffix.lower() or ".jpg"
    folder = Path("/app/storage/tourism_operations") / departure_id
    folder.mkdir(parents=True, exist_ok=True)
    filename = f"{secrets.token_hex(12)}{suffix}"
    (folder / filename).write_bytes(content)
    return {"url": f"/storage/tourism_operations/{departure_id}/{filename}"}


def _distance_meters(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    """Great-circle distance used only for the explicit check-in action."""
    earth_radius = 6_371_000
    delta_lat = radians(lat2 - lat1)
    delta_lon = radians(lon2 - lon1)
    a = sin(delta_lat / 2) ** 2 + cos(radians(lat1)) * cos(radians(lat2)) * sin(delta_lon / 2) ** 2
    return earth_radius * 2 * asin(sqrt(max(0.0, min(1.0, a))))


@router.post("/departures/{departure_id}/participants/{participant_id}/checkin")
async def checkin_participant(
    departure_id: str,
    participant_id: str,
    data: ParticipantCheckinCreate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    departure, _, _ = await _departure_for_operation(departure_id, db, current_user)
    unit = await db.get(TourismUnit, departure.unit_id)
    method = (unit.checkin_method if unit else "qr") or "qr"
    if method == "qr" and not (data.participant_code or "").strip():
        raise HTTPException(status_code=422, detail="Leia o QR Code do cartão de embarque")
    if method == "geolocation":
        if data.latitude is None or data.longitude is None:
            raise HTTPException(status_code=422, detail="A localização é necessária para confirmar o embarque")
        if unit is None or unit.latitude is None or unit.longitude is None:
            raise HTTPException(status_code=409, detail="A unidade ainda não possui geolocalização configurada")
        distance = _distance_meters(data.latitude, data.longitude, unit.latitude, unit.longitude)
        if distance > 200:
            raise HTTPException(status_code=422, detail="Você está fora do local de embarque")
    participant = await db.scalar(select(TourismReservationParticipant).join(
        TourismReservation, TourismReservation.id == TourismReservationParticipant.reservation_id,
    ).where(
        TourismReservationParticipant.id == participant_id,
        TourismReservation.departure_id == departure.id,
        TourismReservationParticipant.deleted_at.is_(None),
    ))
    if participant is None:
        raise HTTPException(status_code=404, detail="Participante não pertence a esta saída")
    if data.participant_code and data.participant_code.strip().upper() != (participant.checkin_code or "").upper():
        raise HTTPException(status_code=422, detail="QR Code não corresponde ao participante")
    participant.checked_in_at = datetime.now(timezone.utc)
    participant.checked_in_by_id = current_user.id
    await db.commit(); await db.refresh(participant)
    return _participant_payload(participant)


@router.post("/departures/{departure_id}/scan")
async def scan_participant_code(
    departure_id: str,
    data: ParticipantCheckinCreate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    raw_code = (data.participant_code or "").strip()
    if not raw_code:
        raise HTTPException(status_code=422, detail="Informe o código do participante")
    parsed = urllib.parse.urlparse(raw_code)
    boarding_token = urllib.parse.parse_qs(parsed.query).get("token", [None])[0]
    code = raw_code.upper()
    departure, _, _ = await _departure_for_operation(departure_id, db, current_user)
    unit = await db.get(TourismUnit, departure.unit_id)
    if unit is not None and (unit.checkin_method or "qr") != "qr":
        raise HTTPException(status_code=409, detail="Esta saída usa validação por geolocalização ou manual")
    participant_query = select(TourismReservationParticipant).join(
        TourismReservation, TourismReservation.id == TourismReservationParticipant.reservation_id,
    ).where(
        TourismReservation.departure_id == departure.id,
        TourismReservationParticipant.deleted_at.is_(None),
    )
    if boarding_token:
        participant_query = participant_query.where(
            TourismReservationParticipant.boarding_token_hash == hashlib.sha256(boarding_token.encode()).hexdigest(),
            TourismReservationParticipant.boarding_token_expires_at >= datetime.now(timezone.utc),
        )
    else:
        participant_query = participant_query.where(TourismReservationParticipant.checkin_code == code)
    participant = await db.scalar(participant_query)
    if participant is None:
        raise HTTPException(status_code=404, detail="QR Code não pertence a esta saída")
    participant.checked_in_at = participant.checked_in_at or datetime.now(timezone.utc)
    participant.checked_in_by_id = current_user.id
    await db.commit(); await db.refresh(participant)
    return _participant_payload(participant)


@router.post("/departures/{departure_id}/participants/{participant_id}/boarding-pass")
async def issue_boarding_pass(
    departure_id: str,
    participant_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Issue a 24-hour opaque web credential for one passenger.

    The raw token is returned once for rendering the QR/link. The database only
    stores its hash, so neither the QR payload nor the database exposes CPF.
    """
    if current_user.role == UserRoleEnum.CUSTOMER:
        departure = await db.scalar(select(TourismDeparture).where(
            TourismDeparture.id == departure_id,
            TourismDeparture.deleted_at.is_(None),
        ))
        if departure is None:
            raise HTTPException(status_code=404, detail="Saída não encontrada")
        reservation_owner = await db.scalar(select(TourismReservation).where(
            TourismReservation.departure_id == departure.id,
            TourismReservation.customer_user_id == current_user.id,
            TourismReservation.deleted_at.is_(None),
        ))
        if reservation_owner is None:
            raise HTTPException(status_code=403, detail="A saída não pertence ao usuário")
        unit = await db.get(TourismUnit, departure.unit_id)
        offer = await db.get(TourismOffer, departure.offer_id)
    else:
        departure, unit, offer = await _departure_for_operation(departure_id, db, current_user)
    participant = await db.scalar(select(TourismReservationParticipant).join(
        TourismReservation, TourismReservation.id == TourismReservationParticipant.reservation_id,
    ).where(
        TourismReservationParticipant.id == participant_id,
        TourismReservation.departure_id == departure.id,
        TourismReservationParticipant.deleted_at.is_(None),
        *([TourismReservationParticipant.reservation_id == reservation_owner.id]
          if current_user.role == UserRoleEnum.CUSTOMER else []),
    ))
    if participant is None:
        raise HTTPException(status_code=404, detail="Passageiro não encontrado nesta saída")
    if current_user.role == UserRoleEnum.CUSTOMER and not (
        (participant.email and participant.email.lower() == (current_user.email or "").lower())
        or (participant.cpf and participant.cpf == current_user.cpf)
    ):
        raise HTTPException(status_code=403, detail="Este cartão não pertence ao usuário")
    raw_token = secrets.token_urlsafe(24)
    participant.boarding_token_hash = hashlib.sha256(raw_token.encode()).hexdigest()
    participant.boarding_token_expires_at = datetime.now(timezone.utc) + timedelta(hours=24)
    participant.boarding_sent_at = datetime.now(timezone.utc)
    await db.commit()
    base_url = settings.PUBLIC_APP_URL.rstrip("/")
    boarding_url = f"{base_url}/boarding?token={urllib.parse.quote(raw_token)}"
    message = (
        f"Seu cartão de embarque ServiceHub para {offer.name} está disponível. "
        f"Saída {departure.departure_number or departure.id[:8].upper()}. "
        f"Apresente o QR Code: {boarding_url}"
    )
    pdf_path = Path("/app/storage/tourism_boarding") / departure.id / f"{participant.id}.pdf"
    write_text_pdf(
        pdf_path,
        "ServiceHub — CARTÃO DE EMBARQUE",
        [
            f"Parceiro: {unit.name}",
            f"Passeio: {offer.name}",
            f"Passageiro: {participant.name}",
            f"Saída: {departure.departure_number or departure.id[:8].upper()}",
            f"Data/hora: {departure.departure_at.astimezone().strftime('%d/%m/%Y %H:%M')}",
            "Apresente este cartão no embarque. O QR Code é individual e válido por 24 horas.",
            boarding_url,
        ],
    )
    email_sent = False
    if participant.email:
        email_sent = EmailService.send_email(
            participant.email,
            "Seu cartão de embarque ServiceHub",
            f"<p>Olá, {participant.name}.</p><p>{message}</p>",
            inline_logo=True,
            attachments=[("cartao-embarque.pdf", pdf_path.read_bytes(), "pdf")],
        )
    phone = "".join(char for char in (participant.phone or "") if char.isdigit())
    return {
        "participant_id": participant.id,
        "expires_at": participant.boarding_token_expires_at.isoformat(),
        "boarding_url": boarding_url,
        "qr_payload": boarding_url,
        "email_sent": email_sent,
        "whatsapp_url": f"https://wa.me/{phone}?text={urllib.parse.quote(message)}" if phone else None,
        "pdf_filename": pdf_path.name,
    }


@router.post("/departures/{departure_id}/incidents", status_code=201)
async def register_operation_incident(
    departure_id: str,
    data: OperationIncidentCreate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    departure, unit, _ = await _departure_for_operation(departure_id, db, current_user)
    if data.reservation_id:
        reservation = await db.scalar(select(TourismReservation).where(
            TourismReservation.id == data.reservation_id,
            TourismReservation.departure_id == departure.id,
        ))
        if reservation is None:
            raise HTTPException(status_code=422, detail="Reserva não pertence a esta saída")
    row = TourismOperationIncident(
        departure_id=departure.id, reservation_id=data.reservation_id,
        tenant_id=unit.tenant_id, reported_by_id=current_user.id,
        description=data.description.strip(), photo_urls=json.dumps(data.photo_urls),
    )
    db.add(row); await db.commit(); await db.refresh(row)
    return {"id": row.id, "description": row.description, "created_at": row.created_at.isoformat()}


@router.post("/departures/{departure_id}/position", status_code=201)
async def update_departure_position(
    departure_id: str,
    data: TripStopCreate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    departure, _, offer = await _departure_for_operation(departure_id, db, current_user)
    if departure.status == "completed":
        raise HTTPException(status_code=409, detail="Este passeio já foi encerrado")
    row = TourismTripStop(
        offer_id=offer.id, trip_date=departure.departure_at.date(),
        label=data.label.strip(), latitude=data.latitude, longitude=data.longitude,
        recorded_by=current_user.id,
    )
    db.add(row); await db.commit(); await db.refresh(row)
    return {"label": row.label, "recorded_at": row.created_at.isoformat(), "latitude": row.latitude, "longitude": row.longitude}


@router.post("/departures/{departure_id}/finish")
async def finish_departure(
    departure_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    departure, _, _ = await _departure_for_operation(departure_id, db, current_user)
    operation = await db.scalar(select(TourismVehicleCheckin).where(
        TourismVehicleCheckin.departure_id == departure.id,
        TourismVehicleCheckin.deleted_at.is_(None),
    ))
    if operation is None:
        raise HTTPException(status_code=409, detail="Registre o check-in do veículo antes de finalizar")
    participant_rows = (await db.scalars(select(TourismReservationParticipant).join(
        TourismReservation, TourismReservation.id == TourismReservationParticipant.reservation_id,
    ).where(
        TourismReservation.departure_id == departure.id,
        TourismReservation.status.in_(["confirmed", "checked_in"]),
        TourismReservationParticipant.deleted_at.is_(None),
    ))).all()
    if any(row.checked_in_at is None for row in participant_rows):
        raise HTTPException(status_code=409, detail="Ainda há participantes sem check-in")
    operation.checked_out_at = datetime.now(timezone.utc)
    departure.status = "completed"
    await db.commit()
    return {"departure_id": departure.id, "status": departure.status, "finished_at": operation.checked_out_at.isoformat()}


@router.post("/reservations", status_code=201)
async def create_reservation(data: ReservationCreate, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    is_staff = current_user.role in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR, UserRoleEnum.SUPER_ADMIN}
    if current_user.role != UserRoleEnum.CUSTOMER and not is_staff:
        raise HTTPException(status_code=403, detail="Perfil não pode criar reservas")
    if current_user.role == UserRoleEnum.CUSTOMER and data.booking_mode == "pre_reservation":
        raise HTTPException(
            status_code=403,
            detail="Pré-reserva está disponível apenas para operadores e gestores. Para solicitar um passeio particular, use Falar com um agente.",
        )
    offer = await db.scalar(select(TourismOffer).where(TourismOffer.id == data.offer_id, TourismOffer.is_active.is_(True)).with_for_update())
    if offer is None: raise HTTPException(status_code=404, detail="Passeio não encontrado")
    unit = await _unit_for_user(db, offer.unit_id, current_user)
    # A public referral URL carries ref_link even when the customer forgets to
    # type the affiliate code. Resolve it server-side and keep the link id on
    # the reservation for auditable commission settlement.
    effective_affiliate_code = data.affiliate_code.strip().upper() if data.affiliate_code else None
    affiliate_link_id = None
    if data.ref_link:
        referral = await db.scalar(select(AffiliateServiceLink).where(
            AffiliateServiceLink.id == data.ref_link,
            AffiliateServiceLink.service_type == "tourism_company",
            AffiliateServiceLink.service_unit_id == offer.unit_id,
            AffiliateServiceLink.status == "approved",
            AffiliateServiceLink.deleted_at.is_(None),
        ))
        if referral is None:
            raise HTTPException(status_code=422, detail="Link de indicação inválido ou expirado")
        ref_user = await db.get(User, referral.affiliate_user_id)
        ref_profile = await db.scalar(select(PartnerProfile).where(
            PartnerProfile.tenant_id == ref_user.tenant_id if ref_user else False,
            PartnerProfile.service_type.in_(("affiliate", "tour_guide")),
        )) if ref_user else None
        if ref_profile is None or not ref_profile.affiliate_code:
            raise HTTPException(status_code=422, detail="Afiliado não está habilitado para receber indicações")
        effective_affiliate_code = ref_profile.affiliate_code
        affiliate_link_id = referral.id
    customer_id: str | None = current_user.id
    customer = current_user if current_user.role == UserRoleEnum.CUSTOMER else None
    if is_staff:
        if data.customer_user_id or data.customer_cpf:
            cpf = "".join(ch for ch in (data.customer_cpf or "") if ch.isdigit())
            identifier = User.id == data.customer_user_id if data.customer_user_id else func.replace(func.replace(User.cpf, ".", ""), "-", "") == cpf
            customer = await db.scalar(select(User).where(identifier, User.role == UserRoleEnum.CUSTOMER, User.is_active.is_(True)))
            if customer is None:
                raise HTTPException(status_code=404, detail="Cliente não encontrado para o CPF informado")
            customer_id = customer.id
        else:
            customer_id = None
    passengers = _normalized_participants(data.passengers, data.party_size, customer, require_primary_contact=is_staff and customer is None)
    onboarding = []
    if is_staff:
        # Staff reservations reuse the same customer onboarding used by rental:
        # CPF links an existing account; a new passenger with e-mail receives
        # a one-time activation link valid for 48 hours. Passengers without
        # e-mail remain valid participants and can complete registration later.
        for index, passenger in enumerate(passengers):
            onboarded, created, delivery = await CustomerOnboardingService.get_or_create(
                db,
                name=passenger["name"],
                cpf=passenger.get("cpf"),
                email=passenger.get("email"),
                phone=passenger.get("phone"),
                source="serviço turístico",
            )
            if onboarded is not None and index == 0 and customer_id is None:
                customer = onboarded
                customer_id = onboarded.id
            if created:
                onboarding.append({"name": passenger["name"], "delivery": delivery})
    departure = None
    if data.departure_id:
        departure = await db.scalar(select(TourismDeparture).where(
            TourismDeparture.id == data.departure_id,
            TourismDeparture.offer_id == offer.id,
            TourismDeparture.unit_id == unit.id,
            TourismDeparture.status == "open",
        ).with_for_update())
        if departure is None:
            raise HTTPException(status_code=422, detail="Saída indisponível para este passeio")
    scheduled_date = departure.departure_at.date() if departure else data.scheduled_date.date()
    capacity_filter = TourismReservation.departure_id == departure.id if departure else TourismReservation.offer_id == offer.id
    # Only paid reservations consume the daily capacity. Pending requests are
    # visible to staff but do not guarantee a seat until payment is confirmed.
    used = int(await db.scalar(select(func.coalesce(func.sum(TourismReservation.party_size), 0)).where(
        capacity_filter, TourismReservation.scheduled_date == scheduled_date,
        TourismReservation.status.in_(["confirmed", "checked_in", "completed"]),
        (TourismReservation.payment_status == "paid") |
        (TourismReservation.amount_paid >= TourismReservation.reservation_fee_amount))) or 0)
    capacity = departure.capacity if departure else offer.capacity_per_day
    if used + data.party_size > capacity and data.booking_mode != "waitlist":
        raise HTTPException(status_code=409, detail="Não há vagas para esta data")
    payment_requested = data.booking_mode in {"pay", "reservation", "pre_reservation"}
    # Staff members are the partner's authenticated decision-maker: their
    # reservation never enters an approval queue.  A customer request made
    # through WhatsApp remains a pre-reservation until payment is confirmed.
    initial_status = "waitlist" if data.booking_mode == "waitlist" else (
        "pending_payment"
        if payment_requested or is_staff
        else "pending_whatsapp"
    )
    # A pre-reservation made by staff has its commercial total defined, but no
    # provider request exists until the staff explicitly chooses the payment
    # mode on the next step.
    # Every pre-reservation has a server-calculated commercial total. Payment
    # can happen later, but the amount is never supplied by the client.
    agreed_amount = offer.price * (data.party_size if (offer.pricing_mode or "per_person") == "per_person" else 1)
    fee_mode = offer.reservation_fee_mode if offer.reservation_fee_mode != "none" else unit.reservation_fee_mode
    fee_value = offer.reservation_fee_value if offer.reservation_fee_mode != "none" else unit.reservation_fee_value
    if fee_mode == "fixed":
        reservation_fee_amount = min(agreed_amount, float(fee_value or 0))
    elif fee_mode == "percentage":
        reservation_fee_amount = agreed_amount * float(fee_value or 0) / 100
    else:
        reservation_fee_amount = 0
    short_number = f"SH-{secrets.token_hex(4).upper()}"
    answers = {**data.answers, "booking_mode": data.booking_mode, "passengers": data.passengers}
    provider_amount, agency_amount, affiliate_amount, operator_amount = _reservation_commissions(
        offer,
        unit,
        agreed_amount,
        data.party_size,
        seller_id=current_user.id if is_staff else None,
        affiliate_code=effective_affiliate_code,
    )
    row = TourismReservation(tenant_id=unit.tenant_id, unit_id=unit.id, offer_id=offer.id,
        customer_user_id=customer_id, seller_id=current_user.id if is_staff else None, scheduled_date=scheduled_date, departure_id=departure.id if departure else None, party_size=data.party_size,
        answers=json.dumps(answers), status=initial_status,
        agreed_amount=agreed_amount,
        reservation_fee_amount=round(reservation_fee_amount, 2),
        payment_mode="full" if data.booking_mode in {"pay", "reservation"} else None,
        reservation_number=short_number,
        fleet_id=departure.fleet_id if departure else offer.fleet_id,
        affiliate_code=effective_affiliate_code, affiliate_link_id=affiliate_link_id,
        affiliate_commission_amount=affiliate_amount,
        operator_commission_amount=operator_amount)
    row.provider_payout_amount = provider_amount
    row.agency_commission_amount = agency_amount
    db.add(row)
    await db.flush()
    participant_rows = [TourismReservationParticipant(
        reservation_id=row.id, name=passenger["name"], birth_date=passenger["birth_date"],
        cpf=passenger["cpf"], phone=passenger["phone"], email=passenger["email"],
        life_vest_requested=passenger["life_vest_requested"], payment_amount=offer.price,
        payment_status="pending", seller_id=current_user.id if is_staff else None,
        affiliate_code=effective_affiliate_code, promotion_code=data.promotion_code,
        checkin_code=f"TP-{secrets.token_hex(5).upper()}",
    ) for passenger in passengers]
    db.add_all(participant_rows)
    payment_intent = None
    if data.booking_mode == "pay":
        payment_intent = await _create_tourism_payment_intent(
            db, row, method=data.payment_method, amount=agreed_amount
        )
    await db.commit(); await db.refresh(row)
    customer_name = getattr(customer, "name", None) or "Cliente"
    message = (
        f"Olá! Sou {customer_name}. Gostaria de reservar {offer.name} em "
        f"{scheduled_date.strftime('%d/%m/%Y')} para {data.party_size} pessoa(s). "
        f"Reserva ServiceHub: {short_number}."
    )
    phone = ''.join(ch for ch in (unit.whatsapp_phone or '') if ch.isdigit())
    return {
        "reservation": _reservation_payload(row, offer, customer, participant_rows),
        "whatsapp_url": f"https://wa.me/{phone}?text={urllib.parse.quote(message)}" if phone else None,
        "message": message,
        "customer_onboarding": onboarding,
        "payment_intent": _payment_intent_payload(payment_intent) if payment_intent else None,
    }


@router.get("/reservations")
async def list_reservations(db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    stmt = (select(TourismReservation, TourismOffer, User, TourismDeparture, TourismFleetItem)
            .join(TourismOffer, TourismOffer.id == TourismReservation.offer_id)
            .outerjoin(User, User.id == TourismReservation.customer_user_id)
            .outerjoin(TourismDeparture, TourismDeparture.id == TourismReservation.departure_id)
            .outerjoin(TourismFleetItem, TourismFleetItem.id == TourismDeparture.fleet_id)
            .order_by(TourismReservation.created_at.desc()))
    if current_user.role == UserRoleEnum.CUSTOMER: stmt = stmt.where(TourismReservation.customer_user_id == current_user.id)
    elif current_user.role != UserRoleEnum.SUPER_ADMIN: stmt = stmt.where(TourismReservation.tenant_id == current_user.tenant_id)
    if current_user.role == UserRoleEnum.OPERATOR:
        stmt = stmt.where(TourismReservation.unit_id.in_(_assigned_tourism_units(current_user)))
    result_rows = (await db.execute(stmt)).all()
    participants = await _participants_for_reservations(db, [row.id for row, _, _, _, _ in result_rows])
    return [
        _reservation_payload(
            row, offer, customer, participants.get(row.id, []), departure, fleet,
        )
        for row, offer, customer, departure, fleet in result_rows
    ]


@router.get("/reservations/{reservation_id}/details")
async def reservation_details(
    reservation_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Return the smallest reservation projection needed by the detail screen.

    Passenger-facing output intentionally excludes commission and platform-fee
    snapshots. Staff receives the operational departure context only after
    normal tenant/unit authorization.
    """
    reservation = await db.scalar(select(TourismReservation).where(
        TourismReservation.id == reservation_id,
        TourismReservation.deleted_at.is_(None),
    ))
    if reservation is None:
        raise HTTPException(status_code=404, detail="Reserva não encontrada")
    is_customer = current_user.role == UserRoleEnum.CUSTOMER
    if is_customer and reservation.customer_user_id != current_user.id:
        raise HTTPException(status_code=403, detail="Reserva não pertence ao usuário")
    if not is_customer and current_user.role != UserRoleEnum.SUPER_ADMIN:
        await _unit_for_user(db, reservation.unit_id, current_user)
    offer = await db.get(TourismOffer, reservation.offer_id)
    unit = await db.get(TourismUnit, reservation.unit_id)
    departure = await db.get(TourismDeparture, reservation.departure_id) if reservation.departure_id else None
    fleet = await db.get(TourismFleetItem, departure.fleet_id) if departure and departure.fleet_id else None
    participants = (await db.scalars(select(TourismReservationParticipant).where(
        TourismReservationParticipant.reservation_id == reservation.id,
        TourismReservationParticipant.deleted_at.is_(None),
    ).order_by(TourismReservationParticipant.created_at))).all()
    payment_rows = (await db.scalars(select(TourismPaymentIntent).where(
        TourismPaymentIntent.reservation_id == reservation.id,
        TourismPaymentIntent.deleted_at.is_(None),
    ).order_by(TourismPaymentIntent.created_at.desc()))).all()
    response = {
        "reservation_number": reservation.reservation_number or reservation.id[:8].upper(),
        "status": reservation.status,
        "payment_status": reservation.payment_status,
        "total": reservation.agreed_amount,
        "amount_paid": reservation.amount_paid,
        "amount_remaining": round(max(0, reservation.agreed_amount - reservation.amount_paid), 2),
        "offer": {
            "name": offer.name if offer else None,
            "description": offer.description if offer else None,
            "photos": _offer_payload(offer)["photos"] if offer else [],
            "itinerary": _offer_payload(offer)["itinerary"] if offer else [],
            "boarding_instructions": offer.boarding_instructions if offer else None,
        },
        "partner": {"name": unit.name if unit else None, "whatsapp_phone": unit.whatsapp_phone if unit else None},
        "departure": {
            "number": departure.departure_number if departure else None,
            "at": departure.departure_at.isoformat() if departure else None,
            "fleet_name": fleet.name if fleet else None,
        },
        "passengers": [_participant_payload(item) for item in participants],
        "payments": [_payment_intent_payload(item) for item in payment_rows],
    }
    if not is_customer:
        response["operation"] = {
            "departure_id": departure.id if departure else None,
            "capacity": departure.capacity if departure else None,
            "fleet_id": fleet.id if fleet else None,
        }
    return response


@router.patch("/reservations/{reservation_id}/participants/{participant_id}/life-vest")
async def update_life_vest_request(
    reservation_id: str,
    participant_id: str,
    data: ParticipantLifeVestUpdate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    reservation = await db.get(TourismReservation, reservation_id)
    if reservation is None:
        raise HTTPException(status_code=404, detail="Reserva não encontrada")
    if current_user.role == UserRoleEnum.CUSTOMER:
        if reservation.customer_user_id != current_user.id:
            raise HTTPException(status_code=403, detail="Reserva não pertence ao usuário")
    else:
        await _unit_for_user(db, reservation.unit_id, current_user)
    participant = await db.scalar(select(TourismReservationParticipant).where(
        TourismReservationParticipant.id == participant_id,
        TourismReservationParticipant.reservation_id == reservation.id,
        TourismReservationParticipant.deleted_at.is_(None),
    ))
    if participant is None:
        raise HTTPException(status_code=404, detail="Passageiro não encontrado")
    participant.life_vest_requested = data.life_vest_requested
    await db.commit(); await db.refresh(participant)
    return _participant_payload(participant)


@router.post("/reservations/{reservation_id}/participants", status_code=201)
async def append_reservation_participants(
    reservation_id: str,
    data: ReservationParticipantsAppend,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Add a sale made by a staff member to an existing tourism reservation."""
    if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR, UserRoleEnum.SUPER_ADMIN}:
        raise HTTPException(status_code=403, detail="Somente a equipe da agência pode incluir passageiros")
    reservation = await db.scalar(select(TourismReservation).where(
        TourismReservation.id == reservation_id
    ).with_for_update())
    if reservation is None or reservation.tenant_id != current_user.tenant_id:
        raise HTTPException(status_code=404, detail="Reserva não encontrada")
    if reservation.status in {"cancelled", "completed", "checked_in"}:
        raise HTTPException(status_code=409, detail="Não é possível incluir passageiros nesta reserva")
    unit = await _unit_for_user(db, reservation.unit_id, current_user)
    offer = await db.scalar(select(TourismOffer).where(TourismOffer.id == reservation.offer_id).with_for_update())
    if offer is None:
        raise HTTPException(status_code=404, detail="Passeio não encontrado")
    customer = await db.get(User, reservation.customer_user_id)
    new_passengers = _normalized_participants(data.passengers, len(data.passengers), customer)
    departure = await db.get(TourismDeparture, reservation.departure_id) if reservation.departure_id else None
    capacity_filter = TourismReservation.departure_id == departure.id if departure else TourismReservation.offer_id == offer.id
    used = int(await db.scalar(select(func.coalesce(func.sum(TourismReservation.party_size), 0)).where(
        capacity_filter,
        TourismReservation.scheduled_date == reservation.scheduled_date,
        TourismReservation.status.in_(["confirmed", "checked_in", "completed"]),
        TourismReservation.payment_status == "paid",
    )) or 0)
    capacity = departure.capacity if departure else offer.capacity_per_day
    if used + len(new_passengers) > capacity:
        raise HTTPException(status_code=409, detail="Não há vagas suficientes para incluir os passageiros")
    rows = [TourismReservationParticipant(
        reservation_id=reservation.id, name=passenger["name"], birth_date=passenger["birth_date"],
        cpf=passenger["cpf"], phone=passenger["phone"], email=passenger["email"],
        life_vest_requested=passenger["life_vest_requested"], payment_amount=offer.price,
        payment_status="pending", seller_id=current_user.id, affiliate_code=data.affiliate_code,
        promotion_code=data.promotion_code,
        checkin_code=f"TP-{secrets.token_hex(5).upper()}",
    ) for passenger in new_passengers]
    db.add_all(rows)
    reservation.party_size += len(rows)
    reservation.agreed_amount = (reservation.agreed_amount or 0) + sum(row.payment_amount for row in rows)
    reservation.status = "pending_payment"
    reservation.payment_status = "partial" if reservation.payment_status == "paid" else "pending"
    payment_intent = await _create_tourism_payment_intent(
        db,
        reservation,
        method="pix",
        amount=sum(row.payment_amount for row in rows),
    )
    await db.commit(); await db.refresh(reservation)
    participants = await _participants_for_reservations(db, [reservation.id])
    return {
        "reservation": _reservation_payload(reservation, offer, customer, participants.get(reservation.id, [])),
        "payment_intent": {
            **_payment_intent_payload(payment_intent),
            "participant_ids": [row.id for row in rows],
        },
        "message": "Passageiros incluídos. O pagamento permanece aguardando confirmação.",
    }


@router.patch("/reservations/{reservation_id}/amount")
async def update_reservation_amount(
    reservation_id: str,
    data: ReservationAmountUpdate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Apply a governed discount; operators need explicit permission."""
    if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR, UserRoleEnum.SUPER_ADMIN}:
        raise HTTPException(status_code=403, detail="Somente a equipe da agência pode ajustar valores")
    if not _has_tourism_amount_permission(current_user):
        raise HTTPException(status_code=403, detail="Seu perfil não permite editar o valor da reserva")
    reservation = await db.scalar(select(TourismReservation).where(
        TourismReservation.id == reservation_id,
        TourismReservation.deleted_at.is_(None),
    ).with_for_update())
    if reservation is None:
        raise HTTPException(status_code=404, detail="Reserva não encontrada")
    await _unit_for_user(db, reservation.unit_id, current_user)
    if reservation.amount_paid > 0:
        raise HTTPException(status_code=409, detail="Não é possível alterar valor após iniciar o pagamento")
    offer = await db.get(TourismOffer, reservation.offer_id)
    if offer is None:
        raise HTTPException(status_code=404, detail="Passeio não encontrado")
    list_price = round((offer.price or 0) * reservation.party_size, 2)
    floor = round(list_price * (1 - (offer.max_discount_percent or 0) / 100), 2)
    if current_user.role != UserRoleEnum.SUPER_ADMIN and data.amount < floor:
        raise HTTPException(
            status_code=422,
            detail=f"O valor não pode ficar abaixo de R$ {floor:.2f} para este passeio",
        )
    reservation.agreed_amount = round(data.amount, 2)
    reservation.provider_payout_amount, reservation.agency_commission_amount, reservation.affiliate_commission_amount, reservation.operator_commission_amount = _reservation_commissions(
        offer,
        await db.get(TourismUnit, reservation.unit_id),
        reservation.agreed_amount,
        reservation.party_size,
        seller_id=reservation.seller_id,
        affiliate_code=reservation.affiliate_code,
    )
    await db.commit(); await db.refresh(reservation)
    return {"reservation_number": reservation.reservation_number, "agreed_amount": reservation.agreed_amount,
            "provider_payout_amount": reservation.provider_payout_amount,
            "agency_commission_amount": reservation.agency_commission_amount,
            "max_discount_percent": offer.max_discount_percent}


@router.post("/reservations/{reservation_id}/payment-intents", status_code=201)
async def create_tourism_payment_intent(
    reservation_id: str,
    data: TourismPaymentIntentCreate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Register a preferred form of payment without collecting payment data."""
    reservation = await db.scalar(select(TourismReservation).where(
        TourismReservation.id == reservation_id
    ).with_for_update())
    if reservation is None:
        raise HTTPException(status_code=404, detail="Reserva não encontrada")
    is_staff = current_user.role in {
        UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR, UserRoleEnum.SUPER_ADMIN,
    }
    if current_user.role == UserRoleEnum.CUSTOMER:
        if reservation.customer_user_id != current_user.id:
            raise HTTPException(status_code=403, detail="Reserva não pertence ao usuário")
    elif is_staff:
        if current_user.role != UserRoleEnum.SUPER_ADMIN:
            await _unit_for_user(db, reservation.unit_id, current_user)
    else:
        raise HTTPException(status_code=403, detail="Perfil não pode solicitar pagamento")
    if reservation.status not in {"pending_whatsapp", "pending_payment"}:
        raise HTTPException(status_code=409, detail="Reserva não está aguardando pagamento")
    if reservation.agreed_amount <= 0:
        raise HTTPException(status_code=422, detail="Defina o valor da reserva antes de gerar pagamento")
    pending_amount = round(max(0, (reservation.agreed_amount or 0) - (reservation.amount_paid or 0)), 2)
    requested_amount = round(data.amount if data.amount is not None else pending_amount, 2)
    if requested_amount <= 0 or requested_amount > pending_amount:
        raise HTTPException(status_code=422, detail="Valor de pagamento inválido para esta reserva")
    if data.method == "in_person" and not (data.transaction_reference or "").strip():
        raise HTTPException(
            status_code=422,
            detail="Informe o número da transação da maquininha para pagamento presencial",
        )
    reservation.status = "pending_payment"
    reservation.payment_mode = "partial" if requested_amount < pending_amount else "full"
    intent = await _create_tourism_payment_intent(
        db,
        reservation,
        method=data.method,
        amount=requested_amount,
        transaction_reference=data.transaction_reference,
    )
    await db.commit()
    return _payment_intent_payload(intent)


@router.post("/reservations/{reservation_id}/payment-confirmation")
async def confirm_tourism_manual_payment(
    reservation_id: str,
    data: TourismManualPaymentConfirmation,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Reconcile a payment recorded by the tourism team.

    The MVP stores the method and transaction reference only.  It does not
    claim that PIX/card was charged.  A provider webhook can later call the
    same state transition with an authenticated system principal.
    """
    if current_user.role not in {
        UserRoleEnum.PARTNER_MANAGER,
        UserRoleEnum.OPERATOR,
        UserRoleEnum.SUPER_ADMIN,
    }:
        raise HTTPException(status_code=403, detail="Somente a equipe do serviço pode confirmar pagamento")
    reservation = await db.scalar(
        select(TourismReservation).where(
            TourismReservation.id == reservation_id,
            TourismReservation.deleted_at.is_(None),
        ).with_for_update()
    )
    if reservation is None:
        raise HTTPException(status_code=404, detail="Reserva turística não encontrada")
    await _unit_for_user(db, reservation.unit_id, current_user)
    if reservation.status in {"cancelled", "completed"}:
        raise HTTPException(status_code=409, detail="A reserva não aceita pagamento neste status")
    if data.method == "in_person" and not (data.transaction_reference or "").strip():
        raise HTTPException(status_code=422, detail="Informe o número da transação da maquininha")
    pending = round(max(0, (reservation.agreed_amount or 0) - (reservation.amount_paid or 0)), 2)
    if data.amount > pending:
        raise HTTPException(status_code=422, detail="O valor excede o saldo pendente da reserva")
    intent = await _create_tourism_payment_intent(
        db, reservation, method=data.method, amount=data.amount,
        transaction_reference=data.transaction_reference,
    )
    reservation.amount_paid = round((reservation.amount_paid or 0) + data.amount, 2)
    reservation.payment_mode = "full" if reservation.amount_paid >= (reservation.agreed_amount or 0) else "partial"
    reservation.payment_status = "paid" if reservation.payment_mode == "full" else "partial"
    # Homologação/MVP: pagamento no estabelecimento continua sendo
    # reconhecido pelo valor efetivamente recebido. O reconhecimento pela
    # margem da agência só ocorre no webhook autenticado do provedor do app.
    _set_financial_recognition(reservation, app_payment_confirmed=False)
    # A configured reservation fee guarantees the spot even when the balance
    # remains open. Without a configured fee, only full payment confirms it.
    fee_paid = reservation.reservation_fee_amount > 0 and reservation.amount_paid >= reservation.reservation_fee_amount
    is_confirmed = reservation.payment_status == "paid" or fee_paid
    reservation.status = "confirmed" if is_confirmed else "pending_payment"
    reservation.confirmed_at = datetime.now(timezone.utc) if is_confirmed else reservation.confirmed_at
    reservation.confirmed_by_id = current_user.id if is_confirmed else reservation.confirmed_by_id
    participants = (await db.scalars(select(TourismReservationParticipant).where(
        TourismReservationParticipant.reservation_id == reservation.id,
        TourismReservationParticipant.deleted_at.is_(None),
    ))).all()
    for participant in participants:
        participant.payment_status = reservation.payment_status
        if reservation.payment_status == "paid":
            participant.paid_at = datetime.now(timezone.utc)
    intent.status = "manually_confirmed"
    intent.confirmed_at = datetime.now(timezone.utc)
    await db.commit()
    await db.refresh(reservation)
    return {
        "reservation": _reservation_payload(reservation, participants=participants),
        "payment": _payment_intent_payload(intent),
        "payment_status": reservation.payment_status,
        "status": reservation.status,
    }


@router.get("/sales")
async def tourism_sales(db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    if current_user.role not in {UserRoleEnum.OPERATOR, UserRoleEnum.PARTNER_MANAGER}:
        raise HTTPException(status_code=403, detail="Acesso exclusivo da equipe da agência")
    stmt = (select(TourismReservation, TourismOffer.name, User.name)
            .join(TourismOffer, TourismOffer.id == TourismReservation.offer_id)
            .outerjoin(User, User.id == TourismReservation.seller_id)
            .where(TourismReservation.tenant_id == current_user.tenant_id)
            .order_by(TourismReservation.scheduled_date.desc()))
    reservation_rows = (await db.execute(stmt)).all()
    reservation_ids = [row.id for row, _, _ in reservation_rows]
    participant_groups = await _participants_for_reservations(db, reservation_ids)
    seller_rows = (await db.execute(select(User.id, User.name))).all()
    seller_names = dict(seller_rows)
    sales = []
    for reservation, offer, fallback_seller in reservation_rows:
        participants = participant_groups.get(reservation.id, [])
        if not participants:
            if current_user.role == UserRoleEnum.OPERATOR and reservation.seller_id != current_user.id:
                continue
            sales.append({"number": reservation.reservation_number, "date": reservation.scheduled_date,
                          "offer": offer, "seller": fallback_seller, "passengers": reservation.party_size,
                          "status": reservation.status, "payment": reservation.payment_status,
                          "amount": reservation.agreed_amount})
            continue
        grouped: dict[str | None, list[TourismReservationParticipant]] = {}
        for participant in participants:
            grouped.setdefault(participant.seller_id, []).append(participant)
        for seller_id, sold in grouped.items():
            if current_user.role == UserRoleEnum.OPERATOR and seller_id != current_user.id:
                continue
            payment = "paid" if all(item.payment_status == "paid" for item in sold) else (
                "partial" if any(item.payment_status == "paid" for item in sold) else "pending"
            )
            sales.append({"number": reservation.reservation_number, "date": reservation.scheduled_date,
                          "offer": offer, "seller": seller_names.get(seller_id), "passengers": len(sold),
                          "status": reservation.status, "payment": payment,
                          "amount": sum(item.payment_amount for item in sold)})
    return sales


@router.get("/commissions/report")
async def commissions_report(
    unit_id: str | None = Query(default=None),
    start: date | None = None,
    end: date | None = None,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN}:
        raise HTTPException(status_code=403, detail="Relatório disponível apenas para gestores")
    stmt = select(TourismReservation).where(
        TourismReservation.tenant_id == current_user.tenant_id,
        TourismReservation.payment_status == "paid",
        TourismReservation.status.in_(["confirmed", "checked_in", "completed"]),
    )
    if unit_id:
        stmt = stmt.where(TourismReservation.unit_id == unit_id)
    if start:
        stmt = stmt.where(TourismReservation.scheduled_date >= start)
    if end:
        stmt = stmt.where(TourismReservation.scheduled_date <= end)
    sellers = dict((await db.execute(select(User.id, User.name).where(User.tenant_id == current_user.tenant_id))).all())
    rows = (await db.scalars(stmt.order_by(TourismReservation.scheduled_date.desc()))).all()
    # Keep the report explicit: the amount charged to the customer is not the
    # agency's revenue when an external partner executes the offer.  This
    # makes the same endpoint useful for the financial tabs (sales, payouts,
    # margin and commissions) without requiring the client to reimplement the
    # split rules.
    gross_sales = sum(row.agreed_amount or 0 for row in rows)
    provider_total = sum(row.provider_payout_amount or 0 for row in rows)
    agency_margin_total = sum(row.agency_commission_amount or 0 for row in rows)
    affiliate_total = sum(row.affiliate_commission_amount or 0 for row in rows)
    operator_total = sum(row.operator_commission_amount or 0 for row in rows)
    company_total = sum(max(0, (row.agency_commission_amount or 0) - (row.affiliate_commission_amount or 0) - (row.operator_commission_amount or 0)) for row in rows)
    return {
        "total_reservations": len(rows),
        "gross_sales_total": round(gross_sales, 2),
        "provider_payout_total": round(provider_total, 2),
        "agency_margin_total": round(agency_margin_total, 2),
        "company_net_total": round(company_total, 2),
        "affiliate_total": round(affiliate_total, 2),
        "operator_total": round(operator_total, 2),
        # Backward-compatible aliases consumed by the current Flutter report.
        "company_total": round(company_total, 2),
        "provider_total": round(provider_total, 2),
        "items": [{"seller_name": sellers.get(row.seller_id), "reservation_number": row.reservation_number, "scheduled_date": row.scheduled_date.isoformat(),
                   "amount": row.agreed_amount, "gross_sale": row.agreed_amount, "affiliate_code": row.affiliate_code,
                   "affiliate_commission": row.affiliate_commission_amount,
                   "operator_commission": row.operator_commission_amount,
                   "provider_payout": row.provider_payout_amount,
                   "agency_commission": row.agency_commission_amount,
                   "agency_margin": row.agency_commission_amount,
                   "company_net": max(0, (row.agency_commission_amount or 0) - (row.affiliate_commission_amount or 0) - (row.operator_commission_amount or 0)),
                   "financial_received_amount": row.financial_received_amount,
                   "financial_recognition_mode": row.financial_recognition_mode} for row in rows],
    }


@router.post("/reservations/{reservation_id}/confirm")
async def confirm_reservation(reservation_id: str, data: ReservationConfirm, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR, UserRoleEnum.SUPER_ADMIN}: raise HTTPException(status_code=403, detail="Sem permissão para confirmar")
    row = await db.scalar(select(TourismReservation).where(TourismReservation.id == reservation_id, TourismReservation.tenant_id == current_user.tenant_id))
    if row is None: raise HTTPException(status_code=404, detail="Pré-reserva não encontrada")
    unit = await _unit_for_user(db, row.unit_id, current_user)
    if data.amount > 0:
        row.agreed_amount = data.amount
        offer = await db.get(TourismOffer, row.offer_id)
        if offer is not None:
            row.provider_payout_amount, row.agency_commission_amount, row.affiliate_commission_amount, row.operator_commission_amount = _reservation_commissions(
                offer,
                unit,
                row.agreed_amount,
                row.party_size,
                seller_id=row.seller_id,
                affiliate_code=row.affiliate_code,
            )
    row.payment_mode = data.payment_mode
    if data.amount == 0:
        if current_user.role == UserRoleEnum.OPERATOR and not unit.allow_operator_unpaid_confirmation:
            raise HTTPException(status_code=403, detail="O gestor não autorizou confirmar sem pagamento")
        row.status = "confirmed"
        row.payment_status = "waived"
        row.confirmed_at = datetime.now(timezone.utc)
        row.confirmed_by_id = current_user.id
    else:
        row.status = "pending_payment"; row.confirmed_at = datetime.now(timezone.utc); row.confirmed_by_id = current_user.id
    await db.commit(); await db.refresh(row); return _reservation_payload(row)


@router.post("/reservations/{reservation_id}/pay")
async def pay_reservation(reservation_id: str, data: ReservationPayment | None = None, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    # Kept as an explicit guard for old app versions. Never let a client-side
    # call settle a reservation, including while the provider is mocked.
    raise HTTPException(
        status_code=409,
        detail="Integração de pagamento ainda não está ativa. Registre apenas a forma de pagamento.",
    )


class TourismCheckin(BaseModel):
    fuel_liters_used: float = Field(default=0, ge=0)
    notes: str | None = None


@router.post("/reservations/{reservation_id}/checkin")
async def checkin_reservation(
    reservation_id: str,
    data: TourismCheckin,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    row = await db.scalar(select(TourismReservation).where(TourismReservation.id == reservation_id))
    if row is None:
        raise HTTPException(status_code=404, detail="Reserva turística não encontrada")
    if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR, UserRoleEnum.SUPER_ADMIN} or row.tenant_id != current_user.tenant_id:
        raise HTTPException(status_code=403, detail="Somente a equipe da agência pode confirmar o embarque")
    await _unit_for_user(db, row.unit_id, current_user)
    if row.status != "confirmed":
        raise HTTPException(status_code=409, detail="A reserva precisa estar confirmada antes do embarque")
    row.status = "checked_in"
    row.checkin_at = datetime.now(timezone.utc)
    row.checkin_by_id = current_user.id
    row.fuel_liters_used = data.fuel_liters_used
    if data.notes:
        answers = json.loads(row.answers or "{}")
        answers["checkin_notes"] = data.notes
        row.answers = json.dumps(answers)
    await db.commit(); await db.refresh(row)
    return _reservation_payload(row)


async def _staff_trip_offer(offer_id: str, db: AsyncSession, user: User):
    if user.role not in {UserRoleEnum.OPERATOR, UserRoleEnum.PARTNER_MANAGER}:
        raise HTTPException(403, "Acesso exclusivo da agência")
    offer = await db.get(TourismOffer, offer_id)
    if not offer:
        raise HTTPException(404, "Passeio não encontrado")
    await _unit_for_user(db, offer.unit_id, user)


@router.get("/offers/{offer_id}/departures/{day}/stops")
async def trip_stops(offer_id: str, day: date, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    await _staff_trip_offer(offer_id, db, current_user)
    rows = await db.scalars(select(TourismTripStop).where(
        TourismTripStop.offer_id == offer_id, TourismTripStop.trip_date == day
    ).order_by(TourismTripStop.created_at, TourismTripStop.id))
    return [{
        "label": r.label, "recorded_at": r.created_at,
        "latitude": r.latitude, "longitude": r.longitude,
    } for r in rows]


@router.post("/offers/{offer_id}/departures/{day}/stops", status_code=201)
async def register_trip_stop(offer_id: str, day: date, data: TripStopCreate, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    await _staff_trip_offer(offer_id, db, current_user)
    active = await db.scalar(select(TourismReservation.id).where(
        TourismReservation.offer_id == offer_id, TourismReservation.scheduled_date == day,
        TourismReservation.status == "checked_in",
    ).limit(1))
    if not active:
        raise HTTPException(409, "Registre o embarque antes de atualizar o itinerário")
    db.add(TourismTripStop(
        offer_id=offer_id, trip_date=day, label=data.label.strip(),
        latitude=data.latitude, longitude=data.longitude,
        recorded_by=current_user.id,
    ))
    await db.commit()
    return {"label": data.label.strip()}
