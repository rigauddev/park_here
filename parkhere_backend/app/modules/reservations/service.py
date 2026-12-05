import json
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from zoneinfo import ZoneInfo
from math import ceil, radians, sin, cos, asin, sqrt

from fastapi import HTTPException
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.modules.parkings.models import Parking, ParkingService
from app.modules.platform_fees.service import PlatformFeeService
from app.modules.reservations.models import Reservation
from app.modules.reservations.schemas import (
    CancelReservationRequest,
    PreCheckinReservationRequest,
    ReservationPlatformFeeSnapshot,
    ReservationResponse,
    ReservationServiceSnapshot,
)
from app.modules.customer_assets.models import Vehicle
from app.modules.users.models.user_model import User
from app.modules.users.models.user_model_role_enum import UserRoleEnum
from app.modules.partners.guide_models import GuideParkingLink
from app.modules.platform_fees.models import PlatformFee
from app.modules.reservations.terms_catalog import (
    TERMS_VERSION,
    build_terms_snapshot,
)


@dataclass
class ReservationPricing:
    base_amount: float
    services_amount: float
    platform_fee_amount: float
    final_total: float
    services_snapshot: list[ReservationServiceSnapshot]
    platform_fee_snapshot: list[dict]


class ReservationService:
    VALID_SPOT_TYPES = {"uncovered", "covered", "vip", "large", "bus", "pickup", "motorhome"}
    VALID_PLANS = {"hourly", "daily", "weekly", "monthly"}
    FREE_CANCELLATION_MINUTES = 5
    # Hourly reservations have a ten-minute checkout window after the
    # contracted period. Expiry is handled by the operator, never by a list
    # or map request (which must remain read-only).
    CHECKOUT_GRACE_MINUTES = 10

    @staticmethod
    async def create_pre_checkin(
        db: AsyncSession,
        data: PreCheckinReservationRequest,
        current_user: User,
    ) -> ReservationResponse:
        if not data.terms_accepted:
            raise HTTPException(
                status_code=422,
                detail=(
                    "You must accept the booking and selected service terms."
                    if data.terms_locale == "en"
                    else "É necessário aceitar os termos da reserva e dos serviços selecionados."
                ),
            )
        if data.terms_version != TERMS_VERSION:
            raise HTTPException(
                status_code=409,
                detail=(
                    "The terms were updated. Review and accept the current version before booking."
                    if data.terms_locale == "en"
                    else "Os termos foram atualizados. Revise e aceite a versão atual antes de reservar."
                ),
            )
        if data.terms_locale not in {"pt_BR", "en"}:
            raise HTTPException(status_code=422, detail="Idioma dos termos inválido.")
        parking = await _get_parking_with_services(db, data.parking_id)
        await _ensure_reservation_permission(db, data, current_user, parking)

        await expire_parking_reservations(db, parking)
        # The route screen can retry after a mobile timeout. If the first
        # request was committed, return that same hold instead of creating a
        # second reservation or showing a misleading conflict.
        if current_user.role == UserRoleEnum.CUSTOMER:
            active = await db.scalar(
                select(Reservation)
                .where(
                    Reservation.user_id == current_user.id,
                    Reservation.status.in_([
                        "pre_reserved",
                        "pending_operator_approval",
                        "confirmed",
                        "checked_in",
                    ]),
                    (Reservation.status != "pre_reserved")
                    | (Reservation.hold_expires_at > datetime.utcnow()),
                )
                .order_by(Reservation.created_at.desc())
                .limit(1)
            )
            if active is not None:
                if active.parking_id == parking.id:
                    active.parking_name = parking.name
                    return to_response(active)
                raise HTTPException(
                    status_code=409,
                    detail="Finalize ou cancele sua reserva ativa antes de criar outra.",
                )
        if parking.available_spots <= 0:
            raise HTTPException(status_code=409, detail="No available spots")

        data.spot_code = await allocate_spot(db, parking, data.spot_code, data.spot_type)

        pricing = await _calculate_pricing(db, parking, data)
        guide_commission_amount, guide_platform_fee_amount, guide_payout_amount = await _guide_commission(
            db, parking.id, data.guide_user_id, pricing.base_amount + pricing.services_amount, data.pricing_plan
        )
        parking.available_spots -= 1
        arrival_estimate_at = _arrival_estimate(data)
        outside_operating_hours = not _arrival_within_operating_hours(
            parking, arrival_estimate_at
        )

        reservation = Reservation(
            parking_id=parking.id,
            status=(
                "pending_operator_approval"
                if outside_operating_hours
                else "pre_reserved"
            ),
            user_id=(
                None
                if data.is_manual_arrival and current_user.role in {
                    UserRoleEnum.OPERATOR,
                    UserRoleEnum.PARTNER_MANAGER,
                    UserRoleEnum.PARKING_ADMIN,
                }
                else current_user.id
            ),
            created_by_user_id=(
                current_user.id
                if data.is_manual_arrival and current_user.role in {
                    UserRoleEnum.OPERATOR,
                    UserRoleEnum.PARTNER_MANAGER,
                    UserRoleEnum.PARKING_ADMIN,
                }
                else None
            ),
            vehicle_id=data.vehicle_id,
            guide_user_id=data.guide_user_id,
            guide_commission_amount=guide_commission_amount,
            guide_platform_fee_amount=guide_platform_fee_amount,
            guide_payout_amount=guide_payout_amount,
            walk_in_plate=data.walk_in_plate,
            walk_in_phone=data.walk_in_phone,
            spot_code=data.spot_code,
            arrival_estimate_at=arrival_estimate_at,
            is_manual_arrival=data.is_manual_arrival,
            route_minutes=data.route_minutes,
            hold_expires_at=arrival_estimate_at + timedelta(minutes=parking.arrival_tolerance_minutes),
            estimated_total=pricing.final_total,
            spot_type=data.spot_type,
            pricing_plan=data.pricing_plan,
            duration_hours=data.duration_hours,
            base_amount=pricing.base_amount,
            services_amount=pricing.services_amount,
            platform_fee_amount=pricing.platform_fee_amount,
            final_total=pricing.final_total,
            notification_status=(
                "awaiting_operating_hours_approval"
                if outside_operating_hours
                else "sent_to_parking"
            ),
            selected_services_snapshot=json.dumps(
                [service.model_dump() for service in pricing.services_snapshot]
            ),
            platform_fee_snapshot=json.dumps(pricing.platform_fee_snapshot),
            terms_accepted_at=datetime.utcnow(),
            terms_version=TERMS_VERSION,
            terms_locale=data.terms_locale,
            accepted_terms_snapshot=json.dumps(
                build_terms_snapshot(data.service_codes, data.terms_locale),
                ensure_ascii=False,
            ),
        )

        db.add(reservation)
        await db.commit()
        await db.refresh(reservation)
        reservation.parking_name = parking.name
        return to_response(reservation)

    @staticmethod
    async def cancel(
        db: AsyncSession,
        reservation_id: str,
        data: CancelReservationRequest,
        current_user: User,
    ) -> ReservationResponse:
        reservation, parking = await _get_reservation_with_parking(db, reservation_id)
        _ensure_cancel_permission(current_user, reservation, parking)

        if reservation.status in {"completed", "checked_out", "expired"}:
            raise HTTPException(
                status_code=409,
                detail="Reservation cannot be cancelled",
            )

        # Mobile retries are common after a timeout. The first request may
        # already have committed the cancellation, so return the persisted
        # state instead of reporting a misleading error.
        if reservation.status == "cancelled":
            actor_name = None
            if reservation.cancelled_by_user_id:
                actor = await db.scalar(
                    select(User).where(User.id == reservation.cancelled_by_user_id)
                )
                actor_name = actor.name if actor else None
            return to_response(reservation).model_copy(
                update={"cancelled_by_name": actor_name}
            )

        if reservation.payment_status == "paid":
            raise HTTPException(
                status_code=409,
                detail="Paid reservations require a refund request; cancellation cannot substitute for a refund.",
            )
        if current_user.role == UserRoleEnum.CUSTOMER and reservation.status not in {
            "pre_reserved",
            "pending_operator_approval",
        }:
            raise HTTPException(
                status_code=409,
                detail="Only an unpaid pre-reservation can be cancelled directly.",
            )

        if reservation.status == "checked_in" and current_user.role not in {
            UserRoleEnum.PARTNER_MANAGER,
            UserRoleEnum.PARKING_ADMIN,
        }:
            raise HTTPException(
                status_code=403,
                detail="Only partner administrator can cancel after check-in",
            )

        fee_amount = (
            0.0
            if current_user.role == UserRoleEnum.CUSTOMER
            else await _calculate_cancellation_fee(db, reservation)
        )
        credit_amount = max((reservation.final_total or 0) - fee_amount, 0) if reservation.payment_status == "paid" else 0

        reservation.status = "cancelled"
        reservation.cancelled_at = datetime.utcnow()
        reservation.cancelled_by_user_id = current_user.id
        reservation.cancellation_reason = data.reason
        reservation.cancellation_fee_amount = fee_amount
        reservation.cancellation_credit_amount = credit_amount
        if reservation.payment_status not in {"paid", "refunded"}:
            reservation.payment_status = "cancelled"

        parking.available_spots = min(parking.available_spots + 1, parking.total_spots)
        await db.commit()
        await db.refresh(reservation)
        response = to_response(reservation)
        return response.model_copy(update={"cancelled_by_name": current_user.name})

    @staticmethod
    async def approve_arrival(
        db: AsyncSession,
        reservation_id: str,
        decision: str,
        current_user: User,
    ) -> ReservationResponse:
        reservation, parking = await _get_reservation_with_parking(db, reservation_id)
        if current_user.role not in {
            UserRoleEnum.OPERATOR,
            UserRoleEnum.PARTNER_MANAGER,
            UserRoleEnum.PARKING_ADMIN,
        } or current_user.tenant_id != parking.tenant_id:
            raise HTTPException(status_code=403, detail="Reservation not allowed")
        if reservation.status != "pending_operator_approval":
            raise HTTPException(status_code=409, detail="Reservation is not awaiting approval")
        if decision == "approve":
            reservation.status = "confirmed" if reservation.payment_status in {
                "paid_pending_approval", "paid"
            } else "pre_reserved"
            reservation.payment_status = (
                "paid" if reservation.payment_status == "paid_pending_approval"
                else reservation.payment_status
            )
            reservation.notification_status = "approved_by_parking"
        else:
            reservation.status = "cancelled"
            reservation.payment_status = "refunded_pending" if reservation.payment_status in {
                "paid_pending_approval", "paid"
            } else "cancelled"
            reservation.cancelled_at = datetime.utcnow()
            reservation.cancellation_reason = "Entrada fora do horário recusada pelo estacionamento."
            parking.available_spots = min(parking.total_spots, parking.available_spots + 1)
            reservation.notification_status = "arrival_rejected"
        await db.commit()
        await db.refresh(reservation)
        return to_response(reservation)

    @staticmethod
    async def checkin(
        db: AsyncSession,
        reservation_id: str,
        current_user: User,
        latitude: float | None = None,
        longitude: float | None = None,
    ) -> ReservationResponse:
        reservation, parking = await _get_reservation_with_parking(db, reservation_id)
        _ensure_reservation_access(current_user, reservation, parking)

        if current_user.role == UserRoleEnum.CUSTOMER:
            geolocation_required = getattr(parking, "checkin_geolocation_required", True)
            if not geolocation_required:
                # The server deliberately does not use a customer-provided
                # coordinate when the partner disabled the requirement.
                latitude = parking.lat
                longitude = parking.lng
            if latitude is None or longitude is None:
                raise HTTPException(
                    status_code=422,
                    detail="Ative a localização para fazer check-in. É necessário informar sua posição.",
                )
            distance = _distance_meters(latitude, longitude, parking.lat, parking.lng)
            if distance > 70:
                raise HTTPException(
                    status_code=403,
                    detail=(
                        "Você precisa estar dentro do estacionamento para fazer check-in. "
                        f"Distância calculada: {round(distance)} m (limite: 70 m). "
                        "Confirme a localização do estacionamento no mapa e tente novamente."
                    ),
                )

        if reservation.status == "pre_reserved" and reservation.hold_expires_at <= datetime.utcnow():
            raise HTTPException(status_code=409, detail="Pre-reservation expired")

        staff_can_checkin_for_checkout_payment = current_user.role in {
            UserRoleEnum.PARTNER_MANAGER,
            UserRoleEnum.PARKING_ADMIN,
            UserRoleEnum.OPERATOR,
        } and reservation.payment_status in {"pending_checkin", "payment_pending"}

        customer_pre_reservation = (
            current_user.role == UserRoleEnum.CUSTOMER
            and reservation.status == "pre_reserved"
        )
        if reservation.status not in {"pre_reserved", "confirmed"} or (
            reservation.payment_status != "paid"
            and not staff_can_checkin_for_checkout_payment
            and not customer_pre_reservation
        ):
            raise HTTPException(
                status_code=409,
                detail="Reservation must be ready before check-in",
            )

        reservation.status = "checked_in"
        reservation.checked_in_at = datetime.utcnow()
        await db.commit()
        await db.refresh(reservation)
        return to_response(reservation)

    @staticmethod
    async def checkout(
        db: AsyncSession,
        reservation_id: str,
        current_user: User,
    ) -> ReservationResponse:
        reservation, parking = await _get_reservation_with_parking(db, reservation_id)
        _ensure_reservation_access(current_user, reservation, parking)

        if reservation.status != "checked_in":
            raise HTTPException(
                status_code=409,
                detail="Reservation must be checked in before checkout",
            )

        excess_minutes, excess_amount = calculate_checkout_excess(
            reservation,
            parking,
        )
        reservation.checkout_grace_minutes = ReservationService.CHECKOUT_GRACE_MINUTES
        reservation.checkout_excess_minutes = excess_minutes
        reservation.checkout_excess_amount = excess_amount
        if reservation.payment_status != "paid":
            reservation.payment_status = "checkout_payment_pending"
            await db.commit()
            raise HTTPException(
                status_code=402,
                detail={
                    "message": "Checkout blocked until payment is completed",
                    "checkout_excess_minutes": excess_minutes,
                    "checkout_excess_amount": excess_amount,
                    "checkout_grace_minutes": ReservationService.CHECKOUT_GRACE_MINUTES,
                    "amount_due": round((reservation.final_total or 0) + excess_amount, 2),
                },
            )

        if excess_amount > 0 and reservation.checkout_excess_paid_at is None:
            reservation.payment_status = "checkout_excess_pending"
            await db.commit()
            raise HTTPException(
                status_code=402,
                detail={
                    "message": "Checkout blocked until excess payment is completed",
                    "checkout_excess_minutes": excess_minutes,
                    "checkout_excess_amount": excess_amount,
                    "checkout_grace_minutes": ReservationService.CHECKOUT_GRACE_MINUTES,
                },
            )

        reservation.status = "completed"
        reservation.checked_out_at = datetime.utcnow()
        parking.available_spots = min(parking.available_spots + 1, parking.total_spots)
        await db.commit()
        await db.refresh(reservation)
        return to_response(reservation)

    @staticmethod
    async def operator_checkout_without_customer(
        db: AsyncSession,
        reservation_id: str,
        current_user: User,
        reason: str,
    ) -> ReservationResponse:
        """Release a checked-in vehicle when the customer left without checkout.

        This is an explicit operator action: it never runs from a read/list
        endpoint and it requires one spot photo to be uploaded separately.
        """
        reservation, parking = await _get_reservation_with_parking(db, reservation_id)
        if current_user.role not in {
            UserRoleEnum.OPERATOR,
            UserRoleEnum.PARTNER_MANAGER,
            UserRoleEnum.PARKING_ADMIN,
        } or current_user.tenant_id != parking.tenant_id:
            raise HTTPException(status_code=403, detail="Reservation not allowed")
        if reservation.status != "checked_in":
            raise HTTPException(status_code=409, detail="Reservation must be checked in before checkout")

        excess_minutes, excess_amount = calculate_checkout_excess(reservation, parking)
        reservation.checkout_grace_minutes = ReservationService.CHECKOUT_GRACE_MINUTES
        reservation.checkout_excess_minutes = excess_minutes
        reservation.checkout_excess_amount = excess_amount
        reservation.status = "completed"
        reservation.checked_out_at = datetime.utcnow()
        reservation.cancellation_reason = (reason or "Cliente deixou o estacionamento sem realizar o checkout.").strip()
        parking.available_spots = min(parking.available_spots + 1, parking.total_spots)
        await db.commit()
        await db.refresh(reservation)
        return to_response(reservation)


async def _get_parking_with_services(db: AsyncSession, parking_id: str) -> Parking:
    result = await db.execute(
        select(Parking)
        .options(selectinload(Parking.services))
        .where(Parking.id == parking_id, Parking.is_active.is_(True))
        .with_for_update()
        .execution_options(populate_existing=True)
    )
    parking = result.scalar_one_or_none()
    if parking is None:
        raise HTTPException(status_code=404, detail="Parking not found")
    return parking


async def _guide_commission(db, parking_id: str, guide_user_id: str | None, base_amount: float, pricing_plan: str) -> tuple[float, float, float]:
    if not guide_user_id:
        return 0.0, 0.0, 0.0
    parking = await db.scalar(select(Parking).where(Parking.id == parking_id))
    guide = await db.scalar(select(User).where(User.id == guide_user_id, User.is_active.is_(True)))
    if parking is None or not parking.accepts_guide_affiliates:
        raise HTTPException(status_code=422, detail='This parking is not accepting guide referrals')
    if guide is None or guide.tenant_id == parking.tenant_id:
        raise HTTPException(status_code=422, detail='Guide must be an active independent partner')
    link = await db.scalar(select(GuideParkingLink).where(
        GuideParkingLink.guide_user_id == guide_user_id,
        GuideParkingLink.parking_id == parking_id,
        GuideParkingLink.status == 'approved',
    ))
    if link is None:
        raise HTTPException(status_code=422, detail='Guide is not affiliated with this parking')
    terms = json.loads(link.commission_terms) if link.commission_terms else {}
    term = terms.get(pricing_plan) or terms.get('long_term') or {}
    commission_type = term.get('commission_type') or link.commission_type
    value = float(term.get('commission_value', link.commission_value or 0))
    gross = round(base_amount * value / 100, 2) if commission_type == 'percentage' else round(value, 2)
    platform = await db.scalar(select(PlatformFee).where(PlatformFee.service_type == 'guide_commission', PlatformFee.is_active.is_(True)))
    platform_rate = float(platform.percentage) if platform else 0.0
    platform_fee = round(gross * platform_rate / 100, 2)
    return gross, platform_fee, round(gross - platform_fee, 2)


async def _get_reservation_with_parking(
    db: AsyncSession,
    reservation_id: str,
) -> tuple[Reservation, Parking]:
    parking_id = await db.scalar(select(Reservation.parking_id).where(Reservation.id == reservation_id))
    if parking_id is None:
        raise HTTPException(status_code=404, detail="Reservation not found")
    parking = await db.scalar(select(Parking).where(Parking.id == parking_id).with_for_update().execution_options(populate_existing=True))
    reservation = await db.scalar(select(Reservation).where(Reservation.id == reservation_id).with_for_update().execution_options(populate_existing=True))
    reservation.parking_lat = parking.lat
    reservation.parking_lng = parking.lng
    reservation.parking_city = parking.city
    reservation.parking_checkin_geolocation_required = getattr(
        parking, "checkin_geolocation_required", True
    )
    return reservation, parking


async def _ensure_reservation_permission(
    db: AsyncSession,
    data: PreCheckinReservationRequest,
    current_user: User,
    parking: Parking,
) -> None:
    if current_user.role == UserRoleEnum.CUSTOMER:
        if data.arrival_now or data.walk_in_plate or data.walk_in_phone or data.is_manual_arrival:
            raise HTTPException(status_code=403, detail="Manual arrival is staff only")
        if not data.vehicle_id:
            raise HTTPException(
                status_code=422,
                detail="Vehicle is required to create a reservation",
            )

        result = await db.execute(
            select(Vehicle).where(
                Vehicle.id == data.vehicle_id,
                Vehicle.user_id == current_user.id,
            )
        )
        if result.scalar_one_or_none() is None:
            raise HTTPException(status_code=403, detail="Vehicle not allowed")
        return

    if current_user.role in {
        UserRoleEnum.PARTNER_MANAGER,
        UserRoleEnum.PARKING_ADMIN,
        UserRoleEnum.OPERATOR,
    }:
        if current_user.tenant_id != parking.tenant_id:
            raise HTTPException(status_code=403, detail="Parking not allowed")
        if data.vehicle_id:
            raise HTTPException(status_code=422, detail="Use walk-in plate and phone for operational reservations")
        if not data.walk_in_plate or not data.walk_in_phone:
            raise HTTPException(status_code=422, detail="Plate and owner phone are required")
        return

    raise HTTPException(status_code=403, detail="Insufficient permissions")


def _ensure_reservation_access(
    current_user: User,
    reservation: Reservation,
    parking: Parking,
) -> None:
    if current_user.role == UserRoleEnum.CUSTOMER:
        if reservation.user_id != current_user.id:
            raise HTTPException(status_code=403, detail="Reservation not allowed")
        return

    if current_user.role in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.PARKING_ADMIN}:
        if current_user.tenant_id != parking.tenant_id:
            raise HTTPException(status_code=403, detail="Reservation not allowed")
        return

    if current_user.role == UserRoleEnum.OPERATOR:
        if current_user.tenant_id != parking.tenant_id:
            raise HTTPException(status_code=403, detail="Reservation not allowed")
        return

    raise HTTPException(status_code=403, detail="Insufficient permissions")


def _ensure_cancel_permission(
    current_user: User,
    reservation: Reservation,
    parking: Parking,
) -> None:
    if current_user.role == UserRoleEnum.CUSTOMER:
        if reservation.user_id != current_user.id:
            raise HTTPException(status_code=403, detail="Reservation not allowed")
        return

    if current_user.role in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.PARKING_ADMIN}:
        if current_user.tenant_id != parking.tenant_id:
            raise HTTPException(status_code=403, detail="Reservation not allowed")
        return

    if current_user.role == UserRoleEnum.OPERATOR:
        if (
            current_user.tenant_id != parking.tenant_id
            or reservation.user_id != current_user.id
        ):
            raise HTTPException(status_code=403, detail="Reservation not allowed")
        if reservation.status == "checked_in":
            raise HTTPException(
                status_code=403,
                detail="Operator cannot cancel checked-in reservation",
            )
        return

    raise HTTPException(status_code=403, detail="Insufficient permissions")


async def _calculate_cancellation_fee(
    db: AsyncSession,
    reservation: Reservation,
) -> float:
    elapsed_minutes = (
        datetime.utcnow() - reservation.created_at.replace(tzinfo=None)
    ).total_seconds() / 60
    if elapsed_minutes <= ReservationService.FREE_CANCELLATION_MINUTES:
        return 0

    parking = await db.scalar(select(Parking).where(Parking.id == reservation.parking_id))
    lines = await PlatformFeeService.calculate_lines(
        db,
        {"cancellation": reservation.final_total or reservation.estimated_total or 0},
        parking.tenant_id if parking else None,
        parking.id if parking else None,
    )
    return sum(line.fee_amount for line in lines)


def _arrival_estimate(data: PreCheckinReservationRequest) -> datetime:
    now = datetime.utcnow()
    if data.arrival_now:
        return now
    if data.arrival_estimate_at:
        try:
            arrival = datetime.fromisoformat(data.arrival_estimate_at.replace("Z", "+00:00"))
            # Legacy operational clients sent Bahia local time without an offset.
            if arrival.tzinfo is None:
                arrival = arrival.replace(tzinfo=ZoneInfo("America/Bahia"))
            arrival = arrival.astimezone(timezone.utc).replace(tzinfo=None)
            if arrival < now - timedelta(minutes=1):
                raise HTTPException(status_code=422, detail="Arrival must not be in the past")
            return max(arrival, now)
        except ValueError as exc:
            raise HTTPException(status_code=422, detail="Invalid arrival estimate") from exc
    return now + timedelta(minutes=data.route_minutes)


def _arrival_within_operating_hours(parking: Parking, arrival: datetime) -> bool:
    """Return whether the requested arrival is inside configured hours."""
    if not parking.operating_hours:
        return True
    try:
        hours = json.loads(parking.operating_hours)
    except (TypeError, json.JSONDecodeError):
        return True
    local = arrival.replace(tzinfo=timezone.utc).astimezone(ZoneInfo("America/Bahia"))
    keys = ("mon", "tue", "wed", "thu", "fri", "sat", "sun")
    rule = hours.get(keys[local.weekday()])
    if not rule or rule.get("closed") is True:
        return False
    try:
        opening = datetime.strptime(rule["open"], "%H:%M").time()
        closing = datetime.strptime(rule["close"], "%H:%M").time()
    except (KeyError, TypeError, ValueError):
        return True
    current = local.time()
    if opening <= closing:
        return opening <= current <= closing
    # overnight operation, e.g. 18:00–06:00
    return current >= opening or current <= closing


def physical_spot_type(index, parking):
    limit = 0
    for kind, count in [("vip", parking.vip_spots), ("bus", parking.bus_spots),
                        ("large", parking.large_spots), ("pickup", parking.pickup_spots),
                        ("motorhome", getattr(parking, 'moto_home_spots', 0))]:
        limit += count
        if index <= limit:
            return kind
    return "covered" if index <= parking.covered_spots else "uncovered"


async def expire_parking_reservations(db, parking):
    expired = (await db.scalars(select(Reservation).where(
        Reservation.parking_id == parking.id,
        Reservation.status.in_(["pre_reserved", "pending_operator_approval"]),
        Reservation.hold_expires_at <= datetime.utcnow(),
        Reservation.payment_status != "paid",
    ).with_for_update().execution_options(populate_existing=True))).all()
    for reservation in expired:
        reservation.status = "cancelled"
        reservation.payment_status = "expired"
        reservation.cancelled_at = datetime.utcnow()
        reservation.cancellation_reason = "Pré-reserva expirada automaticamente."
    parking.available_spots = min(parking.total_spots, parking.available_spots + len(expired))
    await db.flush()


async def expire_user_reservations(db: AsyncSession, user_id: str) -> None:
    """Expire stale holds for one customer before returning their history."""
    rows = (await db.scalars(
        select(Reservation).where(
            Reservation.user_id == user_id,
            Reservation.status.in_(["pre_reserved", "pending_operator_approval"]),
            Reservation.hold_expires_at <= datetime.utcnow(),
            Reservation.payment_status != "paid",
        ).with_for_update()
    )).all()
    if not rows:
        return
    parking_ids = {row.parking_id for row in rows}
    parkings = {
        parking.id: parking
        for parking in (await db.scalars(select(Parking).where(Parking.id.in_(parking_ids)))).all()
    }
    now = datetime.utcnow()
    for reservation in rows:
        reservation.status = "cancelled"
        reservation.payment_status = "expired"
        reservation.cancelled_at = now
        reservation.cancellation_reason = "Pré-reserva expirada automaticamente."
        parking = parkings.get(reservation.parking_id)
        if parking:
            parking.available_spots = min(parking.total_spots, parking.available_spots + 1)
    await db.commit()


async def allocate_spot(db, parking, requested, kind):
    blocked = set(json.loads(getattr(parking, "blocked_spots", None) or "[]"))
    occupied = (await db.scalars(select(Reservation.spot_code).where(
        Reservation.parking_id == parking.id,
        Reservation.status.in_(["pre_reserved", "confirmed", "checked_in"]),
    ).with_for_update())).all()
    used = {code for code in occupied if code}
    # Reserve space for legacy records without physical codes.
    unassigned = sum(code is None for code in occupied)
    for index in range(1, parking.total_spots + 1):
        code = f"V{index:03d}"
        if code in used:
            continue
        if unassigned:
            used.add(code)
            unassigned -= 1
    valid = {f"V{i:03d}": physical_spot_type(i, parking) for i in range(1, parking.total_spots + 1)}
    if requested:
        if requested not in valid or valid[requested] != kind:
            raise HTTPException(status_code=422, detail="Spot code/type does not match parking configuration")
        if requested in used:
            raise HTTPException(status_code=409, detail="Spot already reserved")
        if requested in blocked:
            raise HTTPException(status_code=409, detail="Esta vaga está bloqueada para manutenção")
        return requested
    for code, actual_kind in valid.items():
        if actual_kind == kind and code not in used and code not in blocked:
            return code
    raise HTTPException(status_code=409, detail="No available spots of requested type")


async def _calculate_pricing(
    db: AsyncSession,
    parking: Parking,
    data: PreCheckinReservationRequest,
) -> ReservationPricing:
    _validate_request(data, parking)

    base_amount = _base_amount(parking, data.spot_type, data.pricing_plan, data.duration_hours)
    selected_services = _selected_services(parking.services, data.service_codes)
    services_amount = sum(service.price for service in selected_services)
    # Every reservation has exactly two platform fee lines: 1% paid by the
    # customer and 3% accounted to the partner.  Keep the original line names
    # in the snapshot so older clients and reports remain compatible.
    service_amounts = {
        "reservation_customer": base_amount,
        "reservation_partner": base_amount,
    }
    if services_amount > 0:
        # One global rate covers optional services sold inside the parking.
        # Optional products sold with the reservation are part of the same
        # reservation base and therefore follow the same two fee rates.
        service_amounts["reservation_customer"] += services_amount
        service_amounts["reservation_partner"] += services_amount

    platform_fee_lines = await PlatformFeeService.calculate_lines(
        db, service_amounts, parking.tenant_id, parking.id
    )
    customer_fee = sum(
        line.fee_amount for line in platform_fee_lines
        if line.service_type == "reservation_customer"
    )
    platform_fee_amount = round(customer_fee, 2)
    final_total = base_amount + services_amount + platform_fee_amount

    return ReservationPricing(
        base_amount=base_amount,
        services_amount=services_amount,
        platform_fee_amount=platform_fee_amount,
        final_total=final_total,
        services_snapshot=[
            ReservationServiceSnapshot(
                code=service.code,
                name=service.name,
                price=service.price,
            )
            for service in selected_services
        ],
        platform_fee_snapshot=[line.to_dict() for line in platform_fee_lines],
    )


def _validate_request(data: PreCheckinReservationRequest, parking: Parking) -> None:
    if data.spot_type not in ReservationService.VALID_SPOT_TYPES:
        raise HTTPException(status_code=422, detail="Invalid spot type")

    if data.pricing_plan not in ReservationService.VALID_PLANS:
        raise HTTPException(status_code=422, detail="Invalid pricing plan")

    if data.duration_hours <= 0:
        raise HTTPException(status_code=422, detail="Duration must be greater than zero")

    if data.route_minutes <= 0:
        raise HTTPException(status_code=422, detail="Route minutes must be greater than zero")

    if data.spot_code is not None and not data.spot_code.strip():
        raise HTTPException(status_code=422, detail="Invalid spot code")

    counts = {
        "covered": parking.covered_spots,
        "uncovered": parking.uncovered_spots,
        "vip": parking.vip_spots,
        "large": parking.large_spots,
        "pickup": parking.pickup_spots,
        "bus": parking.bus_spots,
        "motorhome": getattr(parking, "moto_home_spots", 0),
    }
    if counts.get(data.spot_type, 0) <= 0:
        raise HTTPException(status_code=422, detail="Este tipo de vaga não está disponível neste estacionamento")


async def _ensure_spot_available(
    db: AsyncSession,
    parking_id: str,
    spot_code: str,
) -> None:
    result = await db.execute(
        select(Reservation).where(
            Reservation.parking_id == parking_id,
            Reservation.spot_code == spot_code,
            Reservation.status.in_(["pre_reserved", "confirmed", "checked_in"]),
        )
    )
    if result.scalar_one_or_none() is not None:
        raise HTTPException(status_code=409, detail="Spot already reserved")


def _base_amount(
    parking: Parking,
    spot_type: str,
    pricing_plan: str,
    duration_hours: int,
) -> float:
    configured = json.loads(getattr(parking, "category_pricing", None) or "{}").get(spot_type)
    if spot_type in {"covered", "vip"}:
        fallback = {
            "first_hour_price": parking.covered_first_hour_price,
            "additional_hour_price": parking.covered_additional_hour_price,
            "daily_price": parking.covered_daily_price,
            "weekly_price": parking.covered_weekly_price,
            "monthly_price": parking.covered_monthly_price,
        }
    else:
        fallback = {
            "first_hour_price": parking.uncovered_first_hour_price or parking.first_hour_price,
            "additional_hour_price": parking.uncovered_additional_hour_price or parking.additional_hour_price,
            "daily_price": parking.uncovered_daily_price or parking.daily_price,
            "weekly_price": parking.uncovered_weekly_price or parking.weekly_price,
            "monthly_price": parking.uncovered_monthly_price or parking.monthly_price,
        }

    # Older MVP seed rows used {hourly, daily, weekly, monthly}; accept those
    # rows while new management writes the explicit *_price shape. Zero/missing
    # fields inherit the area's configured rate instead of silently charging 0.
    configured = configured or {}
    first_hour = configured.get("first_hour_price", configured.get("hourly", 0)) or fallback["first_hour_price"]
    additional_hour = configured.get("additional_hour_price", configured.get("hourly", 0)) or fallback["additional_hour_price"]
    daily = configured.get("daily_price", configured.get("daily", 0)) or fallback["daily_price"]
    weekly = configured.get("weekly_price", configured.get("weekly", 0)) or fallback["weekly_price"]
    monthly = configured.get("monthly_price", configured.get("monthly", 0)) or fallback["monthly_price"]

    if pricing_plan == "hourly":
        return first_hour + max(duration_hours - 1, 0) * additional_hour
    if pricing_plan == "daily":
        days = max(ceil(duration_hours / 24), 1) if duration_hours > 0 else 1
        return round(daily * days, 2)
    if pricing_plan == "weekly":
        return weekly
    return monthly


def calculate_checkout_excess(
    reservation: Reservation,
    parking: Parking,
) -> tuple[int, float]:
    if (
        reservation.pricing_plan != "hourly"
        or reservation.checked_in_at is None
        or reservation.duration_hours <= 0
    ):
        return 0, 0

    now = datetime.utcnow()
    checked_in_at = reservation.checked_in_at.replace(tzinfo=None)
    elapsed_minutes = max(int((now - checked_in_at).total_seconds() // 60), 0)
    included_minutes = (
        reservation.duration_hours * 60 + ReservationService.CHECKOUT_GRACE_MINUTES
    )
    excess_minutes = max(elapsed_minutes - included_minutes, 0)
    if excess_minutes == 0:
        return 0, 0

    additional_hour = _additional_hour_price(parking, reservation.spot_type)
    excess_amount = ceil(excess_minutes / 60) * additional_hour
    return excess_minutes, round(excess_amount, 2)


def _additional_hour_price(parking: Parking, spot_type: str) -> float:
    configured = json.loads(getattr(parking, "category_pricing", None) or "{}").get(spot_type)
    if configured:
        return configured.get("additional_hour_price", 0) or configured.get("first_hour_price", 0)
    if spot_type in {"covered", "vip"}:
        return parking.covered_additional_hour_price or parking.additional_hour_price
    return parking.uncovered_additional_hour_price or parking.additional_hour_price


def _distance_meters(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    earth_radius = 6371000
    dlat = radians(lat2 - lat1)
    dlon = radians(lon2 - lon1)
    a = sin(dlat / 2) ** 2 + cos(radians(lat1)) * cos(radians(lat2)) * sin(dlon / 2) ** 2
    return earth_radius * 2 * asin(sqrt(a))


def _selected_services(
    services: list[ParkingService],
    requested_codes: list[str],
) -> list[ParkingService]:
    if not requested_codes:
        return []

    requested_codes = list(dict.fromkeys(requested_codes))
    active_services = {service.code: service for service in services if service.is_active}
    missing = [code for code in requested_codes if code not in active_services]

    if missing:
        raise HTTPException(
            status_code=422,
            detail=f"Unavailable services: {', '.join(missing)}",
        )

    return [active_services[code] for code in requested_codes]


def to_response(reservation: Reservation) -> ReservationResponse:
    selected_services = []
    if reservation.selected_services_snapshot:
        selected_services = [
            ReservationServiceSnapshot(**service)
            for service in json.loads(reservation.selected_services_snapshot)
        ]
    platform_fees = []
    if reservation.platform_fee_snapshot:
        platform_fees = [
            ReservationPlatformFeeSnapshot(**fee)
            for fee in json.loads(reservation.platform_fee_snapshot)
        ]
    accepted_terms = []
    if reservation.accepted_terms_snapshot:
        accepted_terms = json.loads(reservation.accepted_terms_snapshot)

    return ReservationResponse(
        id=reservation.id,
        created_at=_utc_iso(reservation.created_at),
        created_by_name=None,
        created_by_phone=None,
        walk_in_plate=reservation.walk_in_plate,
        walk_in_phone=reservation.walk_in_phone,
        parking_id=reservation.parking_id,
        parking_name=getattr(reservation, "parking_name", None),
        parking_lat=getattr(reservation, "parking_lat", None),
        parking_lng=getattr(reservation, "parking_lng", None),
        parking_city=getattr(reservation, "parking_city", None),
        status=reservation.status,
        checked_in_at=_utc_iso(reservation.checked_in_at),
        checked_out_at=_utc_iso(reservation.checked_out_at),
        spot_code=reservation.spot_code,
        arrival_estimate_at=(
            _utc_iso(reservation.arrival_estimate_at)
            if reservation.arrival_estimate_at
            else (
                _utc_iso(reservation.created_at + timedelta(minutes=reservation.route_minutes))
            )
        ),
        is_manual_arrival=reservation.is_manual_arrival,
        route_minutes=reservation.route_minutes,
        hold_expires_at=_utc_iso(reservation.hold_expires_at),
        estimated_total=reservation.estimated_total,
        spot_type=reservation.spot_type,
        pricing_plan=reservation.pricing_plan,
        duration_hours=reservation.duration_hours,
        base_amount=reservation.base_amount,
        services_amount=reservation.services_amount,
        platform_fee_amount=reservation.platform_fee_amount,
        guide_user_id=reservation.guide_user_id,
        guide_commission_amount=reservation.guide_commission_amount,
        guide_platform_fee_amount=reservation.guide_platform_fee_amount,
        guide_payout_amount=reservation.guide_payout_amount,
        final_total=reservation.final_total,
        selected_services=selected_services,
        platform_fees=platform_fees,
        payment_status=reservation.payment_status,
        payment_method=getattr(reservation, "payment_method", None),
        terms_accepted_at=_utc_iso(reservation.terms_accepted_at),
        terms_version=reservation.terms_version,
        terms_locale=reservation.terms_locale,
        accepted_terms=accepted_terms,
        notification_status=reservation.notification_status,
        cancelled_at=_utc_iso(reservation.cancelled_at),
        cancelled_by_user_id=reservation.cancelled_by_user_id,
        cancellation_fee_amount=reservation.cancellation_fee_amount,
        cancellation_credit_amount=reservation.cancellation_credit_amount,
        checkout_grace_minutes=reservation.checkout_grace_minutes,
        checkout_excess_minutes=reservation.checkout_excess_minutes,
        checkout_excess_amount=reservation.checkout_excess_amount,
        checkout_excess_paid_at=_utc_iso(reservation.checkout_excess_paid_at),
    )


def _utc_iso(value: datetime | None) -> str | None:
    """Serialize database timestamps as unambiguous UTC for mobile clients."""
    if value is None:
        return None
    if value.tzinfo is None:
        value = value.replace(tzinfo=timezone.utc)
    return value.astimezone(timezone.utc).isoformat().replace("+00:00", "Z")
