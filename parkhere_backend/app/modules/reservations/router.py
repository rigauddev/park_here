from datetime import datetime, timedelta
from pathlib import Path

from fastapi import APIRouter, Depends, File, Form, HTTPException, Query, UploadFile
from sqlalchemy import or_, select
from sqlalchemy.orm import selectinload
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_db
from app.core.dependencies import get_current_user
from app.core.push_service import PushService
from app.modules.reservations.schemas import (
    CancelReservationRequest,
    ArrivalApprovalRequest,
    PreCheckinReservationRequest,
    ReservationResponse,
)
from app.modules.reservations.service import ReservationService, _get_reservation_with_parking, expire_user_reservations, to_response
from app.modules.reservations.models import Reservation
from app.modules.parkings.models import Parking
from app.modules.users.models.user_model import User
from app.modules.rentals.models.rental_reservation import RentalReservation
from app.modules.rentals.models.vehicle import RentalVehicle
from app.modules.rentals.models.rental_company import RentalCompany
from app.modules.sports_fields.models import SportsFieldReservation, SportsField, SportsReservationParticipant
from app.modules.tourism.models import TourismReservation, TourismOffer, TourismUnit, TourismReservationParticipant

router = APIRouter(prefix="/reservations", tags=["Reservations"])
PHOTO_ROOT = Path('/app/storage/inspection')


_PRIVATE_GUIDE_FIELDS = {"guide_user_id", "guide_commission_amount", "guide_platform_fee_amount", "guide_payout_amount"}


@router.get("/central")
async def central_reservations(
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=15, ge=5, le=30),
    service_type: str | None = Query(default=None),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Unified customer reservation feed, newest first, with bounded pages."""
    if current_user.role.value != "customer":
        raise HTTPException(status_code=403, detail="A central de reservas é exclusiva do cliente")
    rows: list[dict] = []
    customer_summary = {
        "name": current_user.name,
        "email": current_user.email,
        "phone": current_user.phone,
        "cpf": current_user.cpf,
    }
    if service_type in (None, "parking"):
        result = await db.execute(
            select(Reservation, Parking.name).join(Parking, Parking.id == Reservation.parking_id)
            .where(Reservation.user_id == current_user.id)
        )
        rows.extend({"id": r.id, "reservation_number": f"EST-{r.id[:8].upper()}", "service_type": "parking", "partner_name": name,
                     "status": r.status, "payment_status": r.payment_status,
                     "starts_at": r.created_at.isoformat(), "amount": float(r.final_total or r.estimated_total or 0),
                     "customer": customer_summary, "participants": [customer_summary]}
                    for r, name in result.all())
    if service_type in (None, "vehicle_rental"):
        result = await db.execute(
            select(RentalReservation, RentalVehicle, RentalCompany)
            .join(RentalVehicle, RentalVehicle.id == RentalReservation.vehicle_id)
            .join(RentalCompany, RentalCompany.id == RentalReservation.company_id)
            .where(RentalReservation.user_id == current_user.id)
        )
        rows.extend({"id": r.id, "reservation_number": f"LOC-{r.id[:8].upper()}", "company_id": r.company_id, "service_type": "vehicle_rental", "partner_name": c.name,
                     "service_name": f"{v.brand} {v.model}", "status": r.status,
                     "payment_status": r.payment_status, "starts_at": r.start_date.isoformat(),
                     "ends_at": r.end_date.isoformat(), "amount": float(r.final_total or r.total_price or 0),
                     "customer": customer_summary, "participants": [customer_summary]}
                    for r, v, c in result.all())
    if service_type in (None, "sports_field"):
        result = await db.execute(
            select(SportsFieldReservation, SportsField.name).join(SportsField, SportsField.id == SportsFieldReservation.field_id)
            .outerjoin(SportsReservationParticipant, SportsReservationParticipant.reservation_id == SportsFieldReservation.id)
            .where(or_(
                SportsFieldReservation.customer_user_id == current_user.id,
                SportsReservationParticipant.user_id == current_user.id,
            ))
            .distinct()
        )
        rows.extend({"id": r.id, "reservation_number": f"ESP-{r.id[:8].upper()}", "service_type": "sports_field", "partner_name": "Serviço esportivo",
                     "service_name": name, "status": r.status, "payment_status": r.payment_status,
                     "starts_at": r.starts_at.isoformat(), "ends_at": r.ends_at.isoformat(),
                     "amount": float(r.total_amount or 0), "customer": customer_summary,
                     "participants": [{"name": p.name, "cpf": p.cpf, "email": p.email, "phone": p.phone,
                                       "status": p.status, "payment_status": p.payment_status}
                                      for p in await db.scalars(select(SportsReservationParticipant).where(SportsReservationParticipant.reservation_id == r.id))]}
                    for r, name in result.all())
    if service_type in (None, "tourism"):
        result = await db.execute(
            select(TourismReservation, TourismOffer, TourismUnit)
            .join(TourismOffer, TourismOffer.id == TourismReservation.offer_id)
            .join(TourismUnit, TourismUnit.id == TourismReservation.unit_id)
            .outerjoin(TourismReservationParticipant, TourismReservationParticipant.reservation_id == TourismReservation.id)
            .where(or_(
                TourismReservation.customer_user_id == current_user.id,
                TourismReservationParticipant.cpf == current_user.cpf,
            ))
            .distinct()
        )
        rows.extend({"id": r.id, "reservation_number": r.reservation_number,
                     "service_type": "tourism", "partner_name": u.name, "partner_logo_url": u.logo_url,
                     "service_name": o.name,
                     "departure_id": r.departure_id,
                     "status": r.status, "payment_status": r.payment_status,
                     "starts_at": r.scheduled_date.isoformat(), "amount": float(r.agreed_amount or o.price or 0),
                     "party_size": r.party_size, "customer": customer_summary,
                     "participants": [{"id": p.id, "name": p.name, "cpf": p.cpf, "email": p.email, "phone": p.phone,
                                       "payment_status": p.payment_status}
                                      for p in await db.scalars(select(TourismReservationParticipant).where(TourismReservationParticipant.reservation_id == r.id))]}
                    for r, o, u in result.all())
    rows.sort(key=lambda item: item.get("starts_at") or "", reverse=True)
    start = (page - 1) * page_size
    return {"items": rows[start:start + page_size], "page": page, "page_size": page_size, "total": len(rows)}


@router.get("", response_model=list[ReservationResponse], response_model_exclude=_PRIVATE_GUIDE_FIELDS)
async def list_my_reservations(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Return the customer's complete history, including expired reservations."""
    await expire_user_reservations(db, current_user.id)
    result = await db.execute(
        select(Reservation, User.name, Parking.name)
        .outerjoin(User, User.id == Reservation.cancelled_by_user_id)
        .join(Parking, Parking.id == Reservation.parking_id)
        .where(Reservation.user_id == current_user.id)
        .order_by(Reservation.created_at.desc())
    )
    rows = list(result.all())
    reservations = [row[0] for row in rows]
    for reservation, _, parking_name in rows:
        # The mobile client needs the display name without a second request.
        reservation.parking_name = parking_name
        # Include coordinates in the reservation payload for proximity-gated
        # hourly payments and map details.
        parking = await db.scalar(select(Parking).where(Parking.id == reservation.parking_id))
        if parking is not None:
            reservation.parking_lat = parking.lat
            reservation.parking_lng = parking.lng
            reservation.parking_city = parking.city
    actor_names = {reservation.id: name for reservation, name, _ in rows}
    return [
        to_response(reservation).model_copy(
            update={"cancelled_by_name": actor_names.get(reservation.id)}
        )
        for reservation in reservations
    ]


@router.post("/pre-checkin", response_model=ReservationResponse, response_model_exclude=_PRIVATE_GUIDE_FIELDS)
async def create_pre_checkin_reservation(
    data: PreCheckinReservationRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    response = await ReservationService.create_pre_checkin(db, data, current_user)
    parking = await db.scalar(select(Parking).where(Parking.id == data.parking_id))
    if parking is not None:
        await PushService.notify_tenant_staff(
            db,
            parking.tenant_id,
            "Nova reserva recebida",
            f"Uma nova reserva foi criada em {parking.name}.",
            data={"reservation_id": response.id, "service_type": "parking"},
            exclude_user_id=current_user.id,
        )
        await db.commit()
    return response


@router.post("/{reservation_id}/checkin", response_model=ReservationResponse, response_model_exclude=_PRIVATE_GUIDE_FIELDS)
async def checkin_reservation(
    reservation_id: str,
    latitude: float | None = Query(default=None, ge=-90, le=90),
    longitude: float | None = Query(default=None, ge=-180, le=180),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    return await ReservationService.checkin(db, reservation_id, current_user, latitude, longitude)


@router.post("/{reservation_id}/photos")
async def upload_reservation_photo(
    reservation_id: str,
    kind: str,
    file: UploadFile = File(...),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    reservation, parking = await _get_reservation_with_parking(db, reservation_id)
    # Customers upload photos for their own reservation; staff uploads are
    # limited to the parking tenant.
    if current_user.role.value == 'customer':
        if reservation.user_id != current_user.id:
            raise HTTPException(status_code=403, detail='Reservation not allowed')
    elif current_user.tenant_id != parking.tenant_id:
        raise HTTPException(status_code=403, detail='Reservation not allowed')
    if kind not in {'front', 'rear', 'left', 'right', 'spot_exit'}:
        raise HTTPException(status_code=422, detail='Invalid photo kind')
    allowed_types = {None, 'image/jpeg', 'image/png', 'image/heic', 'image/heif', 'image/webp'}
    if file.content_type not in allowed_types:
        raise HTTPException(status_code=415, detail='Formato de imagem não suportado. Use JPG, PNG, HEIC ou WEBP.')
    payload = await file.read()
    if len(payload) > 30 * 1024 * 1024:
        raise HTTPException(status_code=413, detail='A foto deve ter no máximo 30 MB')
    PHOTO_ROOT.mkdir(parents=True, exist_ok=True)
    cutoff = datetime.utcnow() - timedelta(days=30)
    for old in PHOTO_ROOT.glob('*/*'):
        if old.is_file() and datetime.utcfromtimestamp(old.stat().st_mtime) < cutoff:
            old.unlink(missing_ok=True)
    folder = PHOTO_ROOT / reservation_id
    folder.mkdir(parents=True, exist_ok=True)
    extension = {'image/png': 'png', 'image/webp': 'webp', 'image/heic': 'heic', 'image/heif': 'heif'}.get(file.content_type or '', 'jpg')
    target = folder / f'{kind}.{extension}'
    target.write_bytes(payload)
    return {'reservation_id': reservation_id, 'kind': kind, 'retention_days': 30, 'content_type': file.content_type}


@router.get("/{reservation_id}/photos")
async def list_reservation_photos(
    reservation_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """List temporary inspection photos; files are retained for thirty days."""
    reservation, parking = await _get_reservation_with_parking(db, reservation_id)
    allowed = (
        reservation.user_id == current_user.id
        if current_user.role.value == 'customer'
        else current_user.tenant_id == parking.tenant_id
    )
    if not allowed:
        raise HTTPException(status_code=403, detail='Reservation not allowed')
    folder = PHOTO_ROOT / reservation_id
    cutoff = datetime.utcnow() - timedelta(days=30)
    photos = []
    if folder.exists():
        for path in sorted(folder.iterdir()):
            if not path.is_file():
                continue
            if datetime.utcfromtimestamp(path.stat().st_mtime) < cutoff:
                path.unlink(missing_ok=True)
                continue
            photos.append({
                'kind': path.stem,
                'filename': path.name,
                'content_type': f"image/{path.suffix.lstrip('.').lower()}",
                'retention_days': 30,
            })
    return {'reservation_id': reservation_id, 'photos': photos, 'retention_days': 30}


@router.post("/{reservation_id}/checkout", response_model=ReservationResponse, response_model_exclude=_PRIVATE_GUIDE_FIELDS)
async def checkout_reservation(
    reservation_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    return await ReservationService.checkout(db, reservation_id, current_user)


@router.post("/{reservation_id}/operator-checkout", response_model=ReservationResponse, response_model_exclude=_PRIVATE_GUIDE_FIELDS)
async def operator_checkout_reservation(
    reservation_id: str,
    reason: str = Form(...),
    photo: UploadFile = File(...),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Operator releases a checked-in vehicle after the customer leaves.

    The operator must attach one photo of the now-free spot. This explicit
    action replaces the former automatic hourly checkout.
    """
    if photo.content_type not in {None, 'image/jpeg', 'image/png', 'image/heic', 'image/heif', 'image/webp'}:
        raise HTTPException(status_code=415, detail='Formato de imagem não suportado.')
    payload = await photo.read()
    if len(payload) > 30 * 1024 * 1024:
        raise HTTPException(status_code=413, detail='A foto deve ter no máximo 30 MB')
    reservation, parking = await _get_reservation_with_parking(db, reservation_id)
    if current_user.role.value not in {'operator', 'partner_manager', 'parking_admin'} or current_user.tenant_id != parking.tenant_id:
        raise HTTPException(status_code=403, detail='Reservation not allowed')
    folder = PHOTO_ROOT / reservation_id
    folder.mkdir(parents=True, exist_ok=True)
    extension = {'image/png': 'png', 'image/webp': 'webp', 'image/heic': 'heic', 'image/heif': 'heif'}.get(photo.content_type or '', 'jpg')
    (folder / f'spot_exit.{extension}').write_bytes(payload)
    return await ReservationService.operator_checkout_without_customer(
        db, reservation_id, current_user, reason
    )


@router.post("/{reservation_id}/cancel", response_model=ReservationResponse, response_model_exclude=_PRIVATE_GUIDE_FIELDS)
async def cancel_reservation(
    reservation_id: str,
    data: CancelReservationRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    return await ReservationService.cancel(db, reservation_id, data, current_user)


@router.post("/{reservation_id}/arrival-approval", response_model=ReservationResponse, response_model_exclude=_PRIVATE_GUIDE_FIELDS)
async def approve_arrival(
    reservation_id: str,
    data: ArrivalApprovalRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    return await ReservationService.approve_arrival(
        db, reservation_id, data.decision, current_user
    )


@router.get("/search-by-code")
async def search_reservation_by_code(
    code: str = Query(..., min_length=4, max_length=40),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Search for a reservation created by staff/operator to preview before claiming."""
    clean_code = code.strip()
    query = (
        select(Reservation, Parking.name)
        .join(Parking, Parking.id == Reservation.parking_id)
        .where(
            (Reservation.id == clean_code) |
            (Reservation.id.endswith(clean_code))
        )
    )
    row = (await db.execute(query)).first()
    if row is None:
        raise HTTPException(status_code=404, detail="Nenhuma reserva encontrada com este código.")

    res, parking_name = row
    return {
        "id": res.id,
        "parking_id": res.parking_id,
        "parking_name": parking_name,
        "status": res.status.value if hasattr(res.status, 'value') else str(res.status),
        "payment_status": res.payment_status.value if hasattr(res.payment_status, 'value') else str(res.payment_status),
        "pricing_plan": res.pricing_plan.value if hasattr(res.pricing_plan, 'value') else str(res.pricing_plan),
        "vehicle_plate": res.walk_in_plate or getattr(res, 'vehicle_plate', None),
        "final_total": res.final_total,
        "created_at": res.created_at.isoformat() if res.created_at else None,
        "is_claimed": res.user_id is not None,
        "is_mine": res.user_id == current_user.id,
        "can_claim": res.user_id is None,
    }


@router.post("/associate")
async def associate_reservation_to_customer(
    code: str = Form(...),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Claim a staff-created reservation and link it to the customer account."""
    clean_code = code.strip()
    query = (
        select(Reservation, Parking)
        .join(Parking, Parking.id == Reservation.parking_id)
        .where(
            (Reservation.id == clean_code) |
            (Reservation.id.endswith(clean_code))
        )
    )
    row = (await db.execute(query)).first()
    if row is None:
        raise HTTPException(status_code=404, detail="Reserva não encontrada.")

    res, parking = row
    if res.user_id is not None and res.user_id != current_user.id:
        raise HTTPException(
            status_code=409,
            detail="Esta reserva já está associada a outra conta de cliente.",
        )

    if res.user_id is None:
        res.user_id = current_user.id
        # Se houver placa e o cliente possuir o veículo cadastrado, vincula
        if res.walk_in_plate:
            from app.modules.customer_assets.models import Vehicle
            veh = await db.scalar(
                select(Vehicle).where(
                    Vehicle.user_id == current_user.id,
                    Vehicle.license_plate == res.walk_in_plate,
                    Vehicle.is_active.is_(True),
                )
            )
            if veh:
                res.vehicle_id = veh.id

        await db.commit()
        await db.refresh(res)

    res.parking_name = parking.name
    res.parking_latitude = parking.latitude
    res.parking_longitude = parking.longitude
    return to_response(res)
