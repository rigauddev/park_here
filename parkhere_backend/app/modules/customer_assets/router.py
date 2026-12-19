from datetime import datetime

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, ConfigDict, Field, field_validator
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_db
from app.core.dependencies import get_current_user
from app.modules.customer_assets.models import Vehicle, WalletPaymentMethod
from app.modules.reservations.models import Reservation
from app.modules.users.models.user_model import User
from app.modules.users.models.user_model_role_enum import UserRoleEnum
from app.modules.parkings.convenience_models import ParkingConvenienceOrder, ParkingConvenienceOrderItem
from app.modules.parkings.convenience_models import ParkingConvenienceSettings
from app.modules.parkings.convenience_router import ConvenienceOrderPaymentInput
from app.modules.parkings.convenience_router import ConvenienceOrderInput

router = APIRouter(prefix="/customer-assets", tags=["Customer assets"])


@router.post("/convenience-orders/create/{parking_id}", status_code=201)
async def create_customer_convenience_order(
    parking_id: str,
    data: ConvenienceOrderInput,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Create a customer's own tab from the public menu.

    Guests remain read-only; after login the customer owns the comanda and the
    staff can find it by CPF/name and append items through the POS.
    """
    _require_customer(current_user)
    settings = await db.scalar(select(ParkingConvenienceSettings).where(
        ParkingConvenienceSettings.parking_id == parking_id,
        ParkingConvenienceSettings.menu_enabled.is_(True),
    ))
    if settings is None:
        raise HTTPException(status_code=404, detail="Cardápio online indisponível")
    from app.modules.parkings.convenience_models import ParkingConvenienceProduct
    products = (await db.scalars(select(ParkingConvenienceProduct).where(
        ParkingConvenienceProduct.parking_id == parking_id,
        ParkingConvenienceProduct.id.in_([item.product_id for item in data.items]),
        ParkingConvenienceProduct.is_active.is_(True),
    ))).all()
    by_id = {product.id: product for product in products}
    if len(by_id) != len({item.product_id for item in data.items}):
        raise HTTPException(status_code=404, detail="Produto indisponível no cardápio")
    order = ParkingConvenienceOrder(
        tenant_id=current_user.tenant_id,
        parking_id=parking_id,
        service_type="parking",
        service_unit_id=parking_id,
        operator_id=current_user.id,
        customer_user_id=current_user.id,
        customer_name=current_user.name,
        customer_cpf=current_user.cpf,
        customer_phone=current_user.phone,
        table_name=data.table_name,
        reservation_id=data.reservation_id,
        status="open",
    )
    subtotal = 0.0
    db.add(order)
    await db.flush()
    for requested in data.items:
        product = by_id[requested.product_id]
        total = round(float(product.price) * requested.quantity, 2)
        subtotal += total
        db.add(ParkingConvenienceOrderItem(
            order_id=order.id,
            product_id=product.id,
            quantity=requested.quantity,
            unit_price=product.price,
            total_price=total,
        ))
    order.subtotal = round(subtotal, 2)
    order.total_amount = order.subtotal
    await db.commit()
    return {"id": order.id, "status": order.status, "total_amount": order.total_amount}


@router.get("/convenience-orders")
async def list_customer_convenience_orders(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Shows the customer's own tabs without exposing operator or tenant data."""
    _require_customer(current_user)
    orders = (await db.scalars(
        select(ParkingConvenienceOrder)
        .where(ParkingConvenienceOrder.customer_user_id == current_user.id)
        .order_by(ParkingConvenienceOrder.created_at.desc())
        .limit(50)
    )).all()
    response = []
    for order in orders:
        items = (await db.scalars(select(ParkingConvenienceOrderItem).where(
            ParkingConvenienceOrderItem.order_id == order.id,
        ))).all()
        response.append({
            "id": order.id,
            "parking_id": order.parking_id,
            "status": order.status,
            "subtotal": order.subtotal,
            "cover_amount": order.cover_amount,
            "waiter_service_amount": order.waiter_service_amount,
            "tip_amount": order.tip_amount,
            "tip_food_amount": order.tip_food_amount,
            "tip_service_amount": order.tip_service_amount,
            "tip_reason": order.tip_reason,
            "tip_food_rating": order.tip_food_rating,
            "tip_service_rating": order.tip_service_rating,
            "tip_space_rating": order.tip_space_rating,
            "total_amount": order.total_amount,
            "payment_method": order.payment_method,
            "payment_location": order.payment_location,
            "cash_received": order.cash_received,
            "change_amount": order.change_amount,
            "created_at": order.created_at.isoformat() if order.created_at else None,
            "paid_at": order.paid_at.isoformat() if order.paid_at else None,
            "closed_at": order.closed_at.isoformat() if order.closed_at else None,
            "closure_source": order.closure_source,
            "items": [
                {"product_id": item.product_id, "quantity": item.quantity,
                 "unit_price": item.unit_price, "total_price": item.total_price}
                for item in items
            ],
        })
    return response


@router.post("/convenience-orders/{order_id}/pay")
async def pay_customer_convenience_order(
    order_id: str,
    data: ConvenienceOrderPaymentInput,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Allows the customer to request table payment or close at the cashier."""
    _require_customer(current_user)
    order = await db.scalar(select(ParkingConvenienceOrder).where(
        ParkingConvenienceOrder.id == order_id,
        ParkingConvenienceOrder.customer_user_id == current_user.id,
    ))
    if order is None:
        raise HTTPException(status_code=404, detail="Comanda não encontrada")
    if order.status != "closed":
        raise HTTPException(status_code=409, detail="Feche a comanda antes de registrar o pagamento")
    settings = await db.scalar(select(ParkingConvenienceSettings).where(
        ParkingConvenienceSettings.service_type == order.service_type,
        ParkingConvenienceSettings.service_unit_id == order.service_unit_id,
    ))
    include_cover = bool(data.include_cover or (settings and settings.cover_charge_required))
    include_waiter = bool(data.include_waiter_service or (settings and settings.waiter_service_required))
    if include_cover and (not settings or not settings.cover_charge_enabled):
        raise HTTPException(status_code=422, detail="Couvert não está habilitado nesta unidade")
    if include_waiter and (not settings or not settings.waiter_service_enabled):
        raise HTTPException(status_code=422, detail="Taxa de serviço não está habilitada nesta unidade")
    if data.tip_amount > 0 and (not settings or not settings.tips_enabled):
        raise HTTPException(status_code=422, detail="Gorjeta não está habilitada nesta unidade")
    if round(data.tip_food_amount + data.tip_service_amount, 2) != round(data.tip_amount, 2):
        raise HTTPException(status_code=422, detail="Divisão da gorjeta inválida")
    cover = settings.cover_charge if include_cover and settings else 0
    waiter = round(order.subtotal * settings.waiter_service_percent / 100, 2) if include_waiter and settings else 0
    order.cover_selected = include_cover
    order.waiter_service_selected = include_waiter
    order.cover_amount = round(cover, 2)
    order.waiter_service_amount = round(waiter, 2)
    order.tip_amount = round(data.tip_amount, 2)
    order.tip_food_amount = round(data.tip_food_amount, 2)
    order.tip_service_amount = round(data.tip_service_amount, 2)
    order.tip_reason = data.tip_reason.strip() if data.tip_reason else None
    order.tip_food_rating = data.tip_food_rating
    order.tip_service_rating = data.tip_service_rating
    order.tip_space_rating = data.tip_space_rating
    order.total_amount = round(order.subtotal + cover + waiter + order.tip_amount, 2)
    if data.payment_location == "cashier" and data.payment_method == "cash" and (data.cash_received is None or data.cash_received < order.total_amount):
        raise HTTPException(status_code=422, detail="Informe dinheiro recebido suficiente para a comanda")
    order.payment_location = data.payment_location
    order.payment_method = data.payment_method
    order.cash_received = data.cash_received
    order.change_amount = round((data.cash_received or 0) - order.total_amount, 2) if data.payment_method == "cash" else 0
    if data.payment_location == "cashier":
        order.status = "paid"
        order.paid_at = datetime.utcnow()
    await db.commit()
    await db.refresh(order)
    items = (await db.scalars(select(ParkingConvenienceOrderItem).where(ParkingConvenienceOrderItem.order_id == order.id))).all()
    return {
        "id": order.id,
        "status": order.status,
        "payment_method": order.payment_method,
        "payment_location": order.payment_location,
        "total_amount": order.total_amount,
        "change_amount": order.change_amount,
        "items": [{"product_id": item.product_id, "quantity": item.quantity, "unit_price": item.unit_price, "total_price": item.total_price} for item in items],
    }


@router.post("/convenience-orders/{order_id}/close")
async def close_customer_convenience_order(
    order_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _require_customer(current_user)
    order = await db.scalar(select(ParkingConvenienceOrder).where(
        ParkingConvenienceOrder.id == order_id,
        ParkingConvenienceOrder.customer_user_id == current_user.id,
    ))
    if order is None:
        raise HTTPException(status_code=404, detail="Comanda não encontrada")
    if order.status == "closed":
        return {"id": order.id, "status": order.status}
    if order.status != "open":
        raise HTTPException(status_code=409, detail="Somente comandas abertas podem ser fechadas")
    order.status = "closed"
    order.closed_at = datetime.utcnow()
    order.closed_by_id = current_user.id
    order.closure_source = "customer"
    await db.commit()
    return {"id": order.id, "status": order.status, "closed_at": order.closed_at.isoformat()}


@router.post("/convenience-orders/{order_id}/claim")
async def claim_customer_convenience_order(
    order_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Associates a guest tab after the customer completes registration."""
    _require_customer(current_user)
    order = await db.scalar(select(ParkingConvenienceOrder).where(
        ParkingConvenienceOrder.id == order_id,
        ParkingConvenienceOrder.customer_user_id.is_(None),
    ))
    if order is None:
        raise HTTPException(status_code=404, detail="Comanda disponível para associação não encontrada")
    phone_match = bool(current_user.phone and order.customer_phone and
                       "".join(ch for ch in current_user.phone if ch.isdigit()) == "".join(ch for ch in order.customer_phone if ch.isdigit()))
    cpf_match = bool(current_user.cpf and order.customer_cpf and
                     "".join(ch for ch in current_user.cpf if ch.isdigit()) == "".join(ch for ch in order.customer_cpf if ch.isdigit()))
    if not (phone_match or cpf_match):
        raise HTTPException(status_code=403, detail="Os dados da conta não conferem com a comanda")
    order.customer_user_id = current_user.id
    await db.commit()
    return {"id": order.id, "customer_user_id": current_user.id, "status": order.status}


class VehicleRequest(BaseModel):
    vehicle_type: str = Field(default="car", pattern=r"^(car|motorcycle|bicycle)$")
    nickname: str
    plate: str
    brand: str
    model: str
    color: str
    vehicle_document: str
    ownership_type: str = "owner"
    is_active: bool = True
    bicycle_parts: str | None = Field(default=None, max_length=500)


class SavedCardRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    method_type: str = Field(pattern=r"^(credit_card|debit_card)$")
    brand: str = Field(min_length=2, max_length=40)
    cardholder_name: str = Field(min_length=2, max_length=120)
    last_four: str = Field(pattern=r"^\d{4}$")
    expiration_month: int = Field(ge=1, le=12)
    expiration_year: int = Field(ge=2026, le=2099)
    is_default: bool = False

    @field_validator("cardholder_name")
    @classmethod
    def clean_cardholder(cls, value: str) -> str:
        cleaned = " ".join(value.split()).strip()
        if len(cleaned) < 2:
            raise ValueError("Cardholder name is required")
        return cleaned


def _require_customer(user: User) -> None:
    if user.role != UserRoleEnum.CUSTOMER:
        raise HTTPException(status_code=403, detail="Customer account required")


def _saved_card_payload(method: WalletPaymentMethod) -> dict:
    return {
        "id": method.id,
        "type": method.method_type,
        "label": method.label,
        "brand": method.card_brand,
        "holderName": method.cardholder_name,
        "lastFour": method.last_four,
        "expiry": (
            f"{method.expiration_month:02d}/{method.expiration_year % 100:02d}"
            if method.expiration_month and method.expiration_year
            else None
        ),
        "isActive": bool(method.is_active),
    }


@router.get("/payment-methods")
async def list_payment_methods(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _require_customer(current_user)
    result = await db.scalars(
        select(WalletPaymentMethod)
        .where(
            WalletPaymentMethod.user_id == current_user.id,
            WalletPaymentMethod.method_type.in_(["credit_card", "debit_card"]),
        )
        .order_by(WalletPaymentMethod.created_at.desc())
    )
    return [_saved_card_payload(item) for item in result.all()]


@router.post("/payment-methods", status_code=201)
async def save_payment_method(
    data: SavedCardRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _require_customer(current_user)
    if (data.expiration_year, data.expiration_month) < (datetime.utcnow().year, datetime.utcnow().month):
        raise HTTPException(status_code=422, detail="Card expiry date has passed")
    existing = await db.scalars(
        select(WalletPaymentMethod).where(WalletPaymentMethod.user_id == current_user.id)
    )
    methods = existing.all()
    make_default = data.is_default or not any(item.is_active for item in methods)
    if make_default:
        for item in methods:
            item.is_active = False
    method = WalletPaymentMethod(
        user_id=current_user.id,
        method_type=data.method_type,
        label=f"{data.brand} final {data.last_four}",
        last_four=data.last_four,
        card_brand=data.brand,
        cardholder_name=data.cardholder_name,
        expiration_month=data.expiration_month,
        expiration_year=data.expiration_year,
        pix_key=None,
        is_active=make_default,
    )
    db.add(method)
    await db.commit()
    await db.refresh(method)
    return _saved_card_payload(method)


@router.post("/payment-methods/{method_id}/default")
async def set_default_payment_method(
    method_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _require_customer(current_user)
    result = await db.scalars(
        select(WalletPaymentMethod).where(WalletPaymentMethod.user_id == current_user.id)
    )
    methods = result.all()
    target = next(
        (item for item in methods if item.id == method_id and item.method_type in {"credit_card", "debit_card"}),
        None,
    )
    if target is None:
        raise HTTPException(status_code=404, detail="Saved card not found")
    for item in methods:
        item.is_active = item.id == method_id
    await db.commit()
    await db.refresh(target)
    return _saved_card_payload(target)


@router.delete("/payment-methods/{method_id}", status_code=204)
async def delete_payment_method(
    method_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _require_customer(current_user)
    method = await db.scalar(
        select(WalletPaymentMethod).where(
            WalletPaymentMethod.id == method_id,
            WalletPaymentMethod.user_id == current_user.id,
            WalletPaymentMethod.method_type.in_(["credit_card", "debit_card"]),
        )
    )
    if method is None:
        raise HTTPException(status_code=404, detail="Saved card not found")
    await db.delete(method)
    await db.commit()
    return None


@router.get("/vehicles")
async def list_vehicles(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    result = await db.scalars(select(Vehicle).where(Vehicle.user_id == current_user.id))
    return [_vehicle_payload(vehicle) for vehicle in result.all()]


@router.post("/vehicles", status_code=201)
async def create_vehicle(
    data: VehicleRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    if data.is_active:
        vehicles = await db.scalars(select(Vehicle).where(Vehicle.user_id == current_user.id))
        for vehicle in vehicles.all():
            vehicle.is_active = False
    vehicle = Vehicle(user_id=current_user.id, **data.model_dump())
    db.add(vehicle)
    await db.commit()
    await db.refresh(vehicle)
    # Vincula reservas operacionais feitas com placa/telefone antes do cadastro.
    if current_user.phone:
        pending = await db.scalars(
            select(Reservation).where(
                Reservation.walk_in_plate == vehicle.plate,
                Reservation.walk_in_phone == current_user.phone,
                Reservation.user_id.is_(None),
                Reservation.status.in_(['pre_reserved', 'confirmed']),
            )
        )
        for reservation in pending.all():
            reservation.user_id = current_user.id
            reservation.vehicle_id = vehicle.id
        await db.commit()
    return _vehicle_payload(vehicle)


def _vehicle_payload(vehicle: Vehicle) -> dict:
    return {
        "id": vehicle.id,
        "nickname": vehicle.nickname,
        "plate": vehicle.plate,
        "brand": vehicle.brand,
        "model": vehicle.model,
        "color": vehicle.color,
        "documentFileName": vehicle.vehicle_document,
        "ownershipType": vehicle.ownership_type,
        "isActive": vehicle.is_active,
        "vehicleType": vehicle.vehicle_type,
        "bicycleParts": vehicle.bicycle_parts,
    }
