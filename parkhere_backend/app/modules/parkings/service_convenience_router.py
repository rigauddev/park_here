"""Convenience catalog and tabs for every physical service unit.

The legacy parking-management endpoints remain unchanged. This router is the
generic contract used by vehicle-rental and sports-field units; tour guides do
not expose convenience/POS.
"""
from datetime import datetime

from fastapi import APIRouter, Depends, HTTPException, File, UploadFile
from fastapi.responses import FileResponse
from pathlib import Path
from uuid import uuid4
from pydantic import BaseModel, Field
from sqlalchemy import or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_db
from app.core.dependencies import get_current_user
from app.modules.parkings.convenience_models import (
    ParkingConvenienceCategory,
    ParkingConvenienceOrder,
    ParkingConvenienceOrderItem,
    ParkingConvenienceSale,
    ParkingConvenienceSaleItem,
    ParkingConvenienceProduct,
    ParkingConvenienceSettings,
)
from app.modules.parkings.models import Parking
from app.modules.partners.models import PartnerProfile
from app.modules.platform_fees.feature_catalog import feature_by_key
from app.modules.platform_fees.models import PartnerFeatureEntitlement
from app.modules.rentals.models import RentalCompany
from app.modules.users.models.user_model import User
from app.modules.users.models.user_model_role_enum import UserRoleEnum
from app.modules.parkings.convenience_router import (
    ConvenienceCategoryInput,
    ConvenienceOrderInput,
    ConvenienceOrderPaymentInput,
    ConvenienceProductInput,
    ConvenienceSaleInput,
    CancelSaleInput,
    ConvenienceSettingsInput,
    ConvenienceWorkflowInput,
)

router = APIRouter(prefix="/partners/service-convenience", tags=["Service conveniences"])
SUPPORTED_SERVICE_TYPES = {"parking", "vehicle_rental", "sports_field"}


class _Unit:
    def __init__(self, service_type: str, unit_id: str, tenant_id: str, name: str, city: str | None, parking_id: str | None = None):
        self.service_type = service_type
        self.id = unit_id
        self.tenant_id = tenant_id
        self.name = name
        self.city = city
        self.parking_id = parking_id


async def _unit(db: AsyncSession, service_type: str, unit_id: str, user: User | None = None) -> _Unit:
    if service_type not in SUPPORTED_SERVICE_TYPES:
        raise HTTPException(status_code=404, detail="Este serviço não possui módulo de conveniência")
    if service_type == "vehicle_rental":
        query = select(RentalCompany).where(RentalCompany.id == unit_id, RentalCompany.is_active.is_(True))
        if user is not None:
            query = query.where(RentalCompany.tenant_id == user.tenant_id)
        row = await db.scalar(query)
        if row is None:
            raise HTTPException(status_code=404, detail="Locadora não encontrada")
        return _Unit(service_type, row.id, row.tenant_id, row.name, row.city)
    query = select(Parking).where(Parking.id == unit_id, Parking.is_active.is_(True))
    if user is not None:
        query = query.where(Parking.tenant_id == user.tenant_id)
    row = await db.scalar(query)
    if row is None:
        raise HTTPException(status_code=404, detail="Unidade não encontrada")
    if service_type == "sports_field":
        profile = await db.scalar(select(PartnerProfile).where(
            PartnerProfile.tenant_id == row.tenant_id,
            PartnerProfile.service_type == "sports_field",
            PartnerProfile.approval_status == "approved",
        ))
        if profile is None:
            raise HTTPException(status_code=404, detail="Unidade esportiva não encontrada")
    return _Unit(service_type, row.id, row.tenant_id, row.name, row.city, row.id)


async def _guard(db: AsyncSession, user: User, service_type: str, *, mutate: bool = False) -> None:
    if user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.PARKING_ADMIN, UserRoleEnum.OPERATOR}:
        raise HTTPException(status_code=403, detail="Acesso restrito ao parceiro")
    feature = feature_by_key(service_type, "convenience_management")
    entitlement = await db.scalar(select(PartnerFeatureEntitlement).where(
        PartnerFeatureEntitlement.tenant_id == user.tenant_id,
        PartnerFeatureEntitlement.feature_key == "convenience_management",
    ))
    enabled = entitlement.is_enabled if entitlement else bool(feature and feature.get("default_is_enabled"))
    if not enabled:
        raise HTTPException(status_code=403, detail={
            "code": "feature_locked",
            "feature_key": "convenience_management",
            "message": "O módulo de conveniência precisa ser contratado e liberado.",
        })
    if mutate and user.role == UserRoleEnum.OPERATOR:
        raise HTTPException(status_code=403, detail="Somente o gestor pode alterar o catálogo")


def _scope(model, unit: _Unit):
    if unit.service_type == "parking":
        return or_(model.service_unit_id == unit.id, model.parking_id == unit.id)
    return (model.service_type == unit.service_type) & (model.service_unit_id == unit.id)


def _product_payload(item: ParkingConvenienceProduct) -> dict:
    return {
        "id": item.id,
        "parking_id": item.parking_id,
        "service_type": item.service_type,
        "service_unit_id": item.service_unit_id or item.parking_id,
        "category": item.category,
        "category_id": item.category_id,
        "subcategory": item.subcategory,
        "name": item.name,
        "description": item.description,
        "image_url": item.image_url,
        "price": item.price,
        "barcode": item.barcode,
        "stock_quantity": item.stock_quantity,
        "is_active": item.is_active,
    }


def _settings_payload(row: ParkingConvenienceSettings | None, unit: _Unit) -> dict:
    return {
        "parking_id": unit.parking_id,
        "service_type": unit.service_type,
        "service_unit_id": unit.id,
        "menu_enabled": row.menu_enabled if row else False,
        "cover_charge_enabled": row.cover_charge_enabled if row else False,
        "cover_charge_required": row.cover_charge_required if row else False,
        "cover_charge": row.cover_charge if row else 0,
        "waiter_service_enabled": row.waiter_service_enabled if row else False,
        "waiter_service_required": row.waiter_service_required if row else False,
        "waiter_service_percent": row.waiter_service_percent if row else 10,
        "waiter_pix_key": row.waiter_pix_key if row else None,
        "tips_enabled": row.tips_enabled if row else False,
        "tip_food_enabled": row.tip_food_enabled if row else True,
        "tip_service_enabled": row.tip_service_enabled if row else True,
    }


@router.get("/{service_type}/{unit_id}/conveniences")
async def list_products(service_type: str, unit_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    unit = await _unit(db, service_type, unit_id, current_user)
    await _guard(db, current_user, service_type)
    rows = await db.scalars(select(ParkingConvenienceProduct).where(_scope(ParkingConvenienceProduct, unit)).order_by(ParkingConvenienceProduct.category, ParkingConvenienceProduct.name))
    return [_product_payload(row) for row in rows.all()]


@router.post("/{service_type}/{unit_id}/conveniences", status_code=201)
async def create_product(service_type: str, unit_id: str, data: ConvenienceProductInput, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    unit = await _unit(db, service_type, unit_id, current_user)
    await _guard(db, current_user, service_type, mutate=True)
    item = ParkingConvenienceProduct(
        parking_id=unit.parking_id, service_type=unit.service_type,
        service_unit_id=unit.id, **data.model_dump()
    )
    db.add(item)
    await db.commit()
    await db.refresh(item)
    return _product_payload(item)


@router.put("/{service_type}/{unit_id}/conveniences/{product_id}")
async def update_product(service_type: str, unit_id: str, product_id: str, data: ConvenienceProductInput, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    unit = await _unit(db, service_type, unit_id, current_user)
    await _guard(db, current_user, service_type, mutate=True)
    item = await db.scalar(select(ParkingConvenienceProduct).where(ParkingConvenienceProduct.id == product_id, _scope(ParkingConvenienceProduct, unit)))
    if item is None:
        raise HTTPException(status_code=404, detail="Produto não encontrado")
    for key, value in data.model_dump().items():
        setattr(item, key, value)
    await db.commit()
    await db.refresh(item)
    return _product_payload(item)


@router.post("/{service_type}/{unit_id}/conveniences/{product_id}/image")
async def upload_product_image(service_type: str, unit_id: str, product_id: str, file: UploadFile = File(...), db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    unit = await _unit(db, service_type, unit_id, current_user)
    await _guard(db, current_user, service_type, mutate=True)
    item = await db.scalar(select(ParkingConvenienceProduct).where(ParkingConvenienceProduct.id == product_id, _scope(ParkingConvenienceProduct, unit)))
    if item is None:
        raise HTTPException(status_code=404, detail="Produto não encontrado")
    suffix = Path(file.filename or "").suffix.lower()
    if suffix not in {".jpg", ".jpeg", ".png", ".webp"}:
        raise HTTPException(status_code=415, detail="A foto deve estar em JPG, PNG ou WEBP")
    content = await file.read()
    if len(content) > 8 * 1024 * 1024:
        raise HTTPException(status_code=413, detail="A foto deve ter no máximo 8 MB")
    folder = Path("/app/storage/convenience_products") / unit.id
    folder.mkdir(parents=True, exist_ok=True)
    name = f"{product_id}-{uuid4().hex}{suffix}"
    (folder / name).write_bytes(content)
    item.image_url = f"/api/public/service-convenience-products/{product_id}/image/{name}"
    await db.commit()
    return {"image_url": item.image_url}


@router.get("/public/service-convenience-products/{product_id}/image/{name}", include_in_schema=False)
async def read_product_image(product_id: str, name: str, db: AsyncSession = Depends(get_db)):
    item = await db.scalar(select(ParkingConvenienceProduct).where(ParkingConvenienceProduct.id == product_id))
    if item is None:
        raise HTTPException(status_code=404, detail="Produto não encontrado")
    path = Path("/app/storage/convenience_products") / item.service_unit_id / name
    if not path.exists() or path.name != name:
        raise HTTPException(status_code=404, detail="Foto não encontrada")
    return FileResponse(path)


@router.delete("/{service_type}/{unit_id}/conveniences/{product_id}")
async def deactivate_product(service_type: str, unit_id: str, product_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    unit = await _unit(db, service_type, unit_id, current_user)
    await _guard(db, current_user, service_type, mutate=True)
    item = await db.scalar(select(ParkingConvenienceProduct).where(
        ParkingConvenienceProduct.id == product_id, _scope(ParkingConvenienceProduct, unit),
    ))
    if item is None:
        raise HTTPException(status_code=404, detail="Produto não encontrado")
    item.is_active = False
    await db.commit()
    return {"id": item.id, "is_active": item.is_active}


@router.get("/{service_type}/{unit_id}/convenience-categories")
async def list_categories(service_type: str, unit_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    await _unit(db, service_type, unit_id, current_user)
    await _guard(db, current_user, service_type)
    rows = await db.scalars(select(ParkingConvenienceCategory).where(ParkingConvenienceCategory.tenant_id == current_user.tenant_id, ParkingConvenienceCategory.is_active.is_(True)).order_by(ParkingConvenienceCategory.name, ParkingConvenienceCategory.subcategory))
    return [{"id": row.id, "name": row.name, "subcategory": row.subcategory} for row in rows.all()]


@router.post("/{service_type}/{unit_id}/convenience-categories", status_code=201)
async def create_category(service_type: str, unit_id: str, data: ConvenienceCategoryInput, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    await _unit(db, service_type, unit_id, current_user)
    await _guard(db, current_user, service_type, mutate=True)
    row = ParkingConvenienceCategory(tenant_id=current_user.tenant_id, name=data.name.strip(), subcategory=data.subcategory.strip() if data.subcategory else None)
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return {"id": row.id, "name": row.name, "subcategory": row.subcategory}


@router.get("/{service_type}/{unit_id}/convenience-menu/settings")
async def get_settings(service_type: str, unit_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    unit = await _unit(db, service_type, unit_id, current_user)
    await _guard(db, current_user, service_type)
    row = await db.scalar(select(ParkingConvenienceSettings).where(_scope(ParkingConvenienceSettings, unit)))
    return _settings_payload(row, unit)


@router.put("/{service_type}/{unit_id}/convenience-menu/settings")
async def update_settings(service_type: str, unit_id: str, data: ConvenienceSettingsInput, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    unit = await _unit(db, service_type, unit_id, current_user)
    await _guard(db, current_user, service_type, mutate=True)
    row = await db.scalar(select(ParkingConvenienceSettings).where(_scope(ParkingConvenienceSettings, unit)))
    if row is None:
        row = ParkingConvenienceSettings(parking_id=unit.parking_id, service_type=unit.service_type, service_unit_id=unit.id)
        db.add(row)
    for key, value in data.model_dump().items():
        setattr(row, key, value)
    await db.commit()
    await db.refresh(row)
    return _settings_payload(row, unit)


@router.get("/public-menu/{service_type}/{unit_id}")
async def public_menu(service_type: str, unit_id: str, db: AsyncSession = Depends(get_db)):
    unit = await _unit(db, service_type, unit_id)
    row = await db.scalar(select(ParkingConvenienceSettings).where(_scope(ParkingConvenienceSettings, unit)))
    if row is None or not row.menu_enabled:
        raise HTTPException(status_code=404, detail="Menu online indisponível")
    rows = await db.scalars(select(ParkingConvenienceProduct).where(_scope(ParkingConvenienceProduct, unit), ParkingConvenienceProduct.is_active.is_(True)).order_by(ParkingConvenienceProduct.category, ParkingConvenienceProduct.name))
    return {"unit": {"id": unit.id, "name": unit.name, "city": unit.city, "service_type": unit.service_type}, "settings": _settings_payload(row, unit), "products": [_product_payload(item) for item in rows.all()]}


@router.post("/{service_type}/{unit_id}/convenience-sales", status_code=201)
async def create_sale(service_type: str, unit_id: str, data: ConvenienceSaleInput, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    unit = await _unit(db, service_type, unit_id, current_user)
    await _guard(db, current_user, service_type)
    if data.payment_method not in {"cash", "pix", "credit_card", "debit_card"}:
        raise HTTPException(status_code=422, detail="Forma de pagamento inválida")
    ids = [item.product_id for item in data.items]
    products = (await db.scalars(select(ParkingConvenienceProduct).where(
        ParkingConvenienceProduct.id.in_(ids), _scope(ParkingConvenienceProduct, unit),
        ParkingConvenienceProduct.is_active.is_(True),
    ))).all()
    by_id = {item.id: item for item in products}
    if len(by_id) != len(set(ids)):
        raise HTTPException(status_code=404, detail="Produto não encontrado ou inativo")
    total = 0.0
    discount_total = 0.0
    sale_items = []
    for item in data.items:
        product = by_id[item.product_id]
        if product.stock_quantity is not None and product.stock_quantity < item.quantity:
            raise HTTPException(status_code=409, detail=f"Estoque insuficiente para {product.name}")
        base = round(float(product.price) * item.quantity, 2)
        discount = round(base * item.discount_percent / 100, 2)
        line = round(base - discount, 2)
        total += line
        discount_total += discount
        sale_items.append(ParkingConvenienceSaleItem(
            product_id=product.id, quantity=item.quantity, unit_price=product.price,
            total_price=line, discount_percent=item.discount_percent, discount_amount=discount,
        ))
    if data.payment_method == "cash" and (data.cash_received is None or data.cash_received < total):
        raise HTTPException(status_code=422, detail="Informe dinheiro recebido suficiente para a venda")
    sale = ParkingConvenienceSale(
        tenant_id=current_user.tenant_id, parking_id=unit.parking_id,
        service_type=unit.service_type, service_unit_id=unit.id,
        operator_id=current_user.id, payment_method=data.payment_method,
        total_amount=round(total, 2), discount_total=round(discount_total, 2),
        cash_received=data.cash_received,
        change_amount=round((data.cash_received or 0) - total, 2) if data.payment_method == "cash" else 0,
        status="completed", customer_cpf=data.customer_cpf.strip() if data.customer_cpf else None,
    )
    db.add(sale)
    await db.flush()
    for item in sale_items:
        item.sale_id = sale.id
        db.add(item)
        product = by_id[item.product_id]
        if product.stock_quantity is not None:
            product.stock_quantity -= item.quantity
    await db.commit()
    await db.refresh(sale)
    return {
        "id": sale.id, "total_amount": sale.total_amount, "discount_total": sale.discount_total,
        "payment_method": sale.payment_method, "cash_received": sale.cash_received,
        "change_amount": sale.change_amount, "customer_cpf": sale.customer_cpf,
        "status": sale.status, "receipt": {"number": sale.id, "is_fiscal": False},
    }


@router.get("/{service_type}/{unit_id}/convenience-sales")
async def list_sales(service_type: str, unit_id: str, limit: int = 50, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    unit = await _unit(db, service_type, unit_id, current_user)
    await _guard(db, current_user, service_type)
    rows = await db.scalars(select(ParkingConvenienceSale).where(
        _scope(ParkingConvenienceSale, unit),
    ).order_by(ParkingConvenienceSale.created_at.desc()).limit(min(max(limit, 1), 100)))
    return [{
        "id": row.id, "total_amount": row.total_amount, "payment_method": row.payment_method,
        "cash_received": row.cash_received, "change_amount": row.change_amount,
        "status": row.status, "customer_cpf": row.customer_cpf,
        "created_at": row.created_at.isoformat() if row.created_at else None,
    } for row in rows.all()]


@router.post("/{service_type}/{unit_id}/convenience-sales/{sale_id}/cancel")
async def cancel_sale(service_type: str, unit_id: str, sale_id: str, data: CancelSaleInput, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    unit = await _unit(db, service_type, unit_id, current_user)
    await _guard(db, current_user, service_type, mutate=True)
    sale = await db.scalar(select(ParkingConvenienceSale).where(
        ParkingConvenienceSale.id == sale_id, _scope(ParkingConvenienceSale, unit),
    ))
    if sale is None:
        raise HTTPException(status_code=404, detail="Venda não encontrada")
    if sale.status == "cancelled":
        return {"id": sale.id, "status": sale.status}
    sale.status = "cancelled"
    sale.cancelled_at = datetime.utcnow()
    sale.cancelled_by_id = current_user.id
    sale.cancel_reason = data.reason.strip()
    await db.commit()
    return {"id": sale.id, "status": sale.status, "cancel_reason": sale.cancel_reason}


@router.post("/{service_type}/{unit_id}/convenience-orders", status_code=201)
async def create_order(service_type: str, unit_id: str, data: ConvenienceOrderInput, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    unit = await _unit(db, service_type, unit_id, current_user)
    await _guard(db, current_user, service_type)
    products = (await db.scalars(select(ParkingConvenienceProduct).where(ParkingConvenienceProduct.id.in_([item.product_id for item in data.items]), _scope(ParkingConvenienceProduct, unit), ParkingConvenienceProduct.is_active.is_(True)))).all()
    by_id = {item.id: item for item in products}
    if len(by_id) != len(set(item.product_id for item in data.items)):
        raise HTTPException(status_code=404, detail="Produto não encontrado ou inativo")
    order_items = []
    subtotal = 0.0
    for item in data.items:
        product = by_id[item.product_id]
        total = round(float(product.price) * item.quantity, 2)
        subtotal += total
        order_items.append(ParkingConvenienceOrderItem(product_id=product.id, quantity=item.quantity, unit_price=product.price, total_price=total))
    order = ParkingConvenienceOrder(
        tenant_id=current_user.tenant_id, parking_id=unit.parking_id,
        service_type=unit.service_type, service_unit_id=unit.id,
        operator_id=current_user.id, customer_user_id=data.customer_user_id,
        customer_name=data.customer_name.strip() if data.customer_name else None,
        customer_cpf=data.customer_cpf.strip() if data.customer_cpf else None,
        customer_phone=data.customer_phone.strip() if data.customer_phone else None,
        table_name=data.table_name.strip() if data.table_name else None,
        reservation_id=data.reservation_id,
        subtotal=round(subtotal, 2), total_amount=round(subtotal, 2), status="open",
    )
    db.add(order)
    await db.flush()
    for item in order_items:
        item.order_id = order.id
        db.add(item)
    await db.commit()
    await db.refresh(order)
    return _order_payload(order, order_items)


@router.get("/{service_type}/{unit_id}/convenience-orders")
async def list_orders(service_type: str, unit_id: str, status: str | None = None, customer_cpf: str | None = None, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    unit = await _unit(db, service_type, unit_id, current_user)
    await _guard(db, current_user, service_type)
    query = select(ParkingConvenienceOrder).where(_scope(ParkingConvenienceOrder, unit)).order_by(ParkingConvenienceOrder.created_at.desc())
    if status in {"open", "closed", "paid", "cancelled"}:
        query = query.where(ParkingConvenienceOrder.status == status)
    if customer_cpf:
        term = customer_cpf.strip()
        query = query.where(or_(ParkingConvenienceOrder.customer_cpf == term, ParkingConvenienceOrder.table_name == term))
    rows = await db.scalars(query.limit(100))
    result = []
    for order in rows.all():
        items = (await db.scalars(select(ParkingConvenienceOrderItem).where(ParkingConvenienceOrderItem.order_id == order.id))).all()
        result.append(_order_payload(order, items))
    return result


@router.post("/{service_type}/{unit_id}/convenience-orders/{order_id}/pay")
async def pay_order(service_type: str, unit_id: str, order_id: str, data: ConvenienceOrderPaymentInput, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    unit = await _unit(db, service_type, unit_id, current_user)
    await _guard(db, current_user, service_type)
    order = await db.scalar(select(ParkingConvenienceOrder).where(ParkingConvenienceOrder.id == order_id, _scope(ParkingConvenienceOrder, unit)))
    if order is None:
        raise HTTPException(status_code=404, detail="Comanda não encontrada")
    if order.status != "closed":
        raise HTTPException(status_code=409, detail="Feche a comanda antes de registrar o pagamento")
    settings = await db.scalar(select(ParkingConvenienceSettings).where(_scope(ParkingConvenienceSettings, unit)))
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
    if data.payment_method == "cash" and (data.cash_received is None or data.cash_received < order.total_amount):
        raise HTTPException(status_code=422, detail="Informe dinheiro recebido suficiente para a comanda")
    order.payment_method = data.payment_method
    order.cash_received = data.cash_received
    order.change_amount = round((data.cash_received or 0) - order.total_amount, 2) if data.payment_method == "cash" else 0
    order.status = "paid"
    order.paid_at = datetime.utcnow()
    await db.commit()
    await db.refresh(order)
    items = (await db.scalars(select(ParkingConvenienceOrderItem).where(ParkingConvenienceOrderItem.order_id == order.id))).all()
    return _order_payload(order, items)


@router.post("/{service_type}/{unit_id}/convenience-orders/{order_id}/close")
async def close_order(service_type: str, unit_id: str, order_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    unit = await _unit(db, service_type, unit_id, current_user)
    await _guard(db, current_user, service_type)
    order = await db.scalar(select(ParkingConvenienceOrder).where(ParkingConvenienceOrder.id == order_id, _scope(ParkingConvenienceOrder, unit)))
    if order is None:
        raise HTTPException(status_code=404, detail="Comanda não encontrada")
    if order.status == "closed":
        items = (await db.scalars(select(ParkingConvenienceOrderItem).where(ParkingConvenienceOrderItem.order_id == order.id))).all()
        return _order_payload(order, items)
    if order.status != "open":
        raise HTTPException(status_code=409, detail="Somente comandas abertas podem ser fechadas")
    order.status = "closed"
    order.closed_at = datetime.utcnow()
    order.closed_by_id = current_user.id
    order.closure_source = "operator"
    await db.commit()
    await db.refresh(order)
    items = (await db.scalars(select(ParkingConvenienceOrderItem).where(ParkingConvenienceOrderItem.order_id == order.id))).all()
    return _order_payload(order, items)


@router.post("/{service_type}/{unit_id}/convenience-orders/{order_id}/workflow")
async def update_order_workflow(service_type: str, unit_id: str, order_id: str, data: ConvenienceWorkflowInput, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    unit = await _unit(db, service_type, unit_id, current_user)
    await _guard(db, current_user, service_type, mutate=True)
    order = await db.scalar(select(ParkingConvenienceOrder).where(ParkingConvenienceOrder.id == order_id, _scope(ParkingConvenienceOrder, unit)))
    if order is None:
        raise HTTPException(status_code=404, detail="Comanda não encontrada")
    transitions = {"new": {"accept": "accepted", "reject": "rejected"}, "accepted": {"preparing": "preparing", "reject": "rejected"}, "preparing": {"ready": "ready"}, "ready": {"served": "served"}, "served": {}, "rejected": {}}
    target = transitions.get(order.fulfillment_status, {}).get(data.action)
    if target is None:
        raise HTTPException(status_code=409, detail="Ação não disponível para o status atual da comanda")
    if data.action == "reject" and not (data.reason and data.reason.strip()):
        raise HTTPException(status_code=422, detail="Informe o motivo da recusa")
    items = (await db.scalars(select(ParkingConvenienceOrderItem).where(ParkingConvenienceOrderItem.order_id == order.id))).all()
    selected = set(data.item_ids or [])
    for item in items:
        if data.action == "preparing": item.fulfillment_status = "preparing"
        elif data.action == "ready": item.fulfillment_status = "ready"
        elif data.action == "served" and (not selected or item.id in selected): item.fulfillment_status = "served"
    if data.action == "served" and selected and any(item.fulfillment_status != "served" for item in items): target = "ready"
    order.fulfillment_status = target
    order.fulfillment_rejection_reason = data.reason.strip() if data.reason else None
    await db.commit()
    await db.refresh(order)
    items = (await db.scalars(select(ParkingConvenienceOrderItem).where(ParkingConvenienceOrderItem.order_id == order.id))).all()
    return _order_payload(order, items)


@router.post("/{service_type}/{unit_id}/convenience-orders/{order_id}/whatsapp-link")
async def order_whatsapp_link(service_type: str, unit_id: str, order_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    unit = await _unit(db, service_type, unit_id, current_user)
    await _guard(db, current_user, service_type)
    order = await db.scalar(select(ParkingConvenienceOrder).where(ParkingConvenienceOrder.id == order_id, _scope(ParkingConvenienceOrder, unit)))
    if order is None:
        raise HTTPException(status_code=404, detail="Comanda não encontrada")
    if not order.customer_phone:
        raise HTTPException(status_code=422, detail="Cadastre o telefone do cliente para enviar a comanda")
    import urllib.parse
    phone = "".join(ch for ch in order.customer_phone if ch.isdigit())
    web_link = f"https://app.servicehub.com/comandas/{order.id}"
    message = f"Sua comanda ServiceHub está disponível. Cadastre-se para acompanhar e pagar: {web_link}\nAndroid: https://play.google.com/store/apps/details?id=br.servicehub.app\niPhone: https://apps.apple.com/app/servicehub"
    order.whatsapp_sent_at = datetime.utcnow()
    await db.commit()
    return {"order_id": order.id, "phone": phone, "web_link": web_link, "message": message, "whatsapp_url": f"https://wa.me/{phone}?text={urllib.parse.quote(message)}"}


def _order_payload(order: ParkingConvenienceOrder, items) -> dict:
    return {
        "id": order.id, "parking_id": order.parking_id,
        "service_type": order.service_type,
        "service_unit_id": order.service_unit_id or order.parking_id,
        "customer_user_id": order.customer_user_id,
        "customer_name": order.customer_name, "customer_cpf": order.customer_cpf,
        "customer_phone": order.customer_phone, "status": order.status,
        "fulfillment_status": order.fulfillment_status,
        "fulfillment_rejection_reason": order.fulfillment_rejection_reason,
        "table_name": order.table_name, "reservation_id": order.reservation_id,
        "payment_method": order.payment_method,
        "payment_location": order.payment_location,
        "subtotal": order.subtotal,
        "cover_amount": order.cover_amount, "waiter_service_amount": order.waiter_service_amount,
        "cover_selected": order.cover_selected, "waiter_service_selected": order.waiter_service_selected,
        "tip_amount": order.tip_amount, "tip_food_amount": order.tip_food_amount,
        "tip_service_amount": order.tip_service_amount, "tip_reason": order.tip_reason,
        "tip_food_rating": order.tip_food_rating, "tip_service_rating": order.tip_service_rating,
        "tip_space_rating": order.tip_space_rating,
        "total_amount": order.total_amount, "cash_received": order.cash_received,
        "change_amount": order.change_amount,
        "created_at": order.created_at.isoformat() if order.created_at else None,
        "closed_at": order.closed_at.isoformat() if order.closed_at else None,
        "closed_by_id": order.closed_by_id, "closure_source": order.closure_source,
        "whatsapp_sent_at": order.whatsapp_sent_at.isoformat() if order.whatsapp_sent_at else None,
        "paid_at": order.paid_at.isoformat() if order.paid_at else None,
        "items": [{"id": item.id, "product_id": item.product_id, "quantity": item.quantity, "unit_price": item.unit_price, "total_price": item.total_price, "fulfillment_status": item.fulfillment_status} for item in items],
    }
