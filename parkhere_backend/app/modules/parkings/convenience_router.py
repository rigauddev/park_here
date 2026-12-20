from datetime import datetime
from fastapi import APIRouter, Depends, HTTPException, File, UploadFile
from fastapi.responses import FileResponse
from pathlib import Path
from uuid import uuid4
from pydantic import BaseModel, Field, field_validator
from sqlalchemy import desc, select, or_
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.core.database import get_db
from app.core.dependencies import get_current_user
from app.core.security import verify_password
from app.modules.parkings.convenience_models import (
    ParkingConvenienceCategory,
    ParkingConvenienceProduct,
    ParkingConvenienceSale,
    ParkingConvenienceSaleItem,
    ParkingConvenienceSettings,
    ParkingConvenienceOrder,
    ParkingConvenienceOrderItem,
)
from app.modules.partners.cash_session_models import PartnerCashSession, PartnerCashBleed
from app.modules.parkings.models import Parking
from app.modules.users.models.user_model import User
from app.modules.users.models.user_model_role_enum import UserRoleEnum
from app.modules.partners.models import PartnerProfile
from app.modules.partners.router import _require_operator_permission, _user_permissions
from app.modules.platform_fees.models import PartnerFeatureEntitlement
from app.modules.platform_fees.feature_catalog import feature_by_key

router = APIRouter(prefix="/partners/parking-management", tags=["Parking conveniences"])


class ConvenienceProductInput(BaseModel):
    category_id: str | None = None
    category: str = Field(min_length=1, max_length=80)
    subcategory: str | None = Field(default=None, max_length=80)
    name: str = Field(min_length=1, max_length=160)
    description: str | None = Field(default=None, max_length=500)
    image_url: str | None = Field(default=None, max_length=500)
    price: float = Field(ge=0, allow_inf_nan=False)
    barcode: str | None = Field(default=None, max_length=80)
    stock_quantity: int | None = Field(default=None, ge=0, le=2_000_000)
    is_active: bool = True

    @field_validator("category", "subcategory", "name", "description", mode="before")
    @classmethod
    def strip_text(cls, value):
        return value.strip() if isinstance(value, str) else value


def _payload(item: ParkingConvenienceProduct) -> dict:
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


class ConvenienceCategoryInput(BaseModel):
    name: str = Field(min_length=1, max_length=80)
    subcategory: str | None = Field(default=None, max_length=80)


class ConvenienceSettingsInput(BaseModel):
    menu_enabled: bool = False
    cover_charge_enabled: bool = False
    cover_charge_required: bool = False
    cover_charge: float = Field(default=0, ge=0, allow_inf_nan=False)
    waiter_service_enabled: bool = False
    waiter_service_required: bool = False
    waiter_service_percent: float = Field(default=10, ge=0, le=100, allow_inf_nan=False)
    waiter_pix_key: str | None = Field(default=None, max_length=120)
    tips_enabled: bool = False
    tip_food_enabled: bool = True
    tip_service_enabled: bool = True


class SaleItemInput(BaseModel):
    product_id: str
    quantity: int = Field(ge=1, le=999)
    discount_percent: float = Field(default=0, ge=0, le=100)


class ConvenienceSaleInput(BaseModel):
    items: list[SaleItemInput] = Field(min_length=1)
    payment_method: str = "cash"
    cash_received: float | None = Field(default=None, ge=0, allow_inf_nan=False)
    customer_cpf: str | None = Field(default=None, max_length=14)


class ConvenienceOrderInput(BaseModel):
    items: list[SaleItemInput] = Field(min_length=1)
    customer_user_id: str | None = None
    customer_name: str | None = Field(default=None, max_length=160)
    customer_cpf: str | None = Field(default=None, max_length=14)
    customer_phone: str | None = Field(default=None, max_length=30)
    table_name: str | None = Field(default=None, max_length=80)
    reservation_id: str | None = None


class ConvenienceWorkflowInput(BaseModel):
    action: str = Field(pattern=r"^(accept|reject|preparing|ready|served)$")
    reason: str | None = Field(default=None, max_length=240)
    item_ids: list[str] | None = None


class ConvenienceOrderPaymentInput(BaseModel):
    payment_method: str = "cash"
    payment_location: str = Field(default="cashier", pattern=r"^(cashier|table)$")
    cash_received: float | None = Field(default=None, ge=0, allow_inf_nan=False)
    include_cover: bool = False
    include_waiter_service: bool = False
    tip_amount: float = Field(default=0, ge=0, allow_inf_nan=False)
    tip_food_amount: float = Field(default=0, ge=0, allow_inf_nan=False)
    tip_service_amount: float = Field(default=0, ge=0, allow_inf_nan=False)
    tip_reason: str | None = Field(default=None, max_length=120)
    tip_food_rating: int | None = Field(default=None, ge=1, le=5)
    tip_service_rating: int | None = Field(default=None, ge=1, le=5)
    tip_space_rating: int | None = Field(default=None, ge=1, le=5)


class CancelSaleInput(BaseModel):
    reason: str = Field(min_length=3, max_length=200)
    manager_password: str | None = None


class ConvenienceBleedInput(BaseModel):
    amount: float = Field(gt=0)
    reason: str = Field(min_length=3, max_length=255)
    notes: str | None = None


async def _unit(db: AsyncSession, parking_id: str, user: User) -> Parking:
    if user.role not in {
        UserRoleEnum.PARTNER_MANAGER,
        UserRoleEnum.PARKING_ADMIN,
        UserRoleEnum.OPERATOR,
    }:
        raise HTTPException(status_code=403, detail="Acesso restrito ao parceiro")
    parking = await db.scalar(
        select(Parking).where(Parking.id == parking_id, Parking.tenant_id == user.tenant_id)
    )
    if parking is None:
        raise HTTPException(status_code=404, detail="Unidade não encontrada")
    return parking


async def _ensure_access(
    db: AsyncSession,
    user: User,
    *,
    mutate: bool = False,
    operator_permission: str | None = None,
) -> None:
    profile = await db.scalar(select(PartnerProfile).where(PartnerProfile.tenant_id == user.tenant_id))
    feature = feature_by_key(profile.service_type if profile else None, 'convenience_management')
    entitlement = await db.scalar(select(PartnerFeatureEntitlement).where(
        PartnerFeatureEntitlement.tenant_id == user.tenant_id,
        PartnerFeatureEntitlement.feature_key == 'convenience_management',
    ))
    enabled = entitlement.is_enabled if entitlement else (feature or {}).get('default_is_enabled', False)
    if not enabled:
        raise HTTPException(status_code=403, detail={
            'code': 'feature_locked',
            'feature_key': 'convenience_management',
            'message': 'O módulo de conveniências precisa ser contratado e liberado.',
        })
    if mutate and user.role == UserRoleEnum.OPERATOR:
        if operator_permission:
            _require_operator_permission(user, operator_permission)
        else:
            raise HTTPException(status_code=403, detail='Somente o gestor pode alterar conveniências')


@router.get("/{parking_id}/conveniences")
async def list_conveniences(
    parking_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _unit(db, parking_id, current_user)
    await _ensure_access(db, current_user)
    items = await db.scalars(
        select(ParkingConvenienceProduct)
        .where(ParkingConvenienceProduct.parking_id == parking_id)
        .order_by(ParkingConvenienceProduct.category, ParkingConvenienceProduct.name)
    )
    return [_payload(item) for item in items.all()]


@router.get("/{parking_id}/convenience-categories")
async def list_convenience_categories(
    parking_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _unit(db, parking_id, current_user)
    await _ensure_access(db, current_user)
    rows = await db.scalars(select(ParkingConvenienceCategory).where(
        ParkingConvenienceCategory.tenant_id == current_user.tenant_id,
        ParkingConvenienceCategory.is_active.is_(True),
    ).order_by(ParkingConvenienceCategory.name, ParkingConvenienceCategory.subcategory))
    return [{"id": row.id, "name": row.name, "subcategory": row.subcategory} for row in rows.all()]


@router.get("/{parking_id}/convenience-menu/settings")
async def get_convenience_menu_settings(
    parking_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _unit(db, parking_id, current_user)
    await _ensure_access(db, current_user)
    row = await db.scalar(
        select(ParkingConvenienceSettings).where(
            ParkingConvenienceSettings.parking_id == parking_id
        )
    )
    if row is None:
        return {
            "parking_id": parking_id,
            "menu_enabled": False,
            "cover_charge_enabled": False,
            "cover_charge_required": False,
            "cover_charge": 0,
            "waiter_service_enabled": False,
            "waiter_service_required": False,
            "waiter_service_percent": 10,
            "waiter_pix_key": None,
            "tips_enabled": False,
            "tip_food_enabled": True,
            "tip_service_enabled": True,
        }
    return _settings_payload(row)


@router.put("/{parking_id}/convenience-menu/settings")
async def update_convenience_menu_settings(
    parking_id: str,
    data: ConvenienceSettingsInput,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _unit(db, parking_id, current_user)
    await _ensure_access(db, current_user, mutate=True)
    row = await db.scalar(
        select(ParkingConvenienceSettings).where(
            ParkingConvenienceSettings.parking_id == parking_id
        )
    )
    if row is None:
        row = ParkingConvenienceSettings(
            parking_id=parking_id, service_type="parking", service_unit_id=parking_id
        )
        db.add(row)
    for field, value in data.model_dump().items():
        setattr(row, field, value)
    await db.commit()
    await db.refresh(row)
    return _settings_payload(row)


@router.get("/public-menu/{parking_id}")
async def public_convenience_menu(
    parking_id: str,
    db: AsyncSession = Depends(get_db),
):
    """QR/menu endpoint: catalog only, never exposes tenant or operator data."""
    parking = await db.scalar(select(Parking).where(Parking.id == parking_id, Parking.is_active.is_(True)))
    if parking is None:
        raise HTTPException(status_code=404, detail="Unidade não encontrada")
    row = await db.scalar(
        select(ParkingConvenienceSettings).where(
            ParkingConvenienceSettings.parking_id == parking_id
        )
    )
    if row is None or not row.menu_enabled:
        raise HTTPException(status_code=404, detail="Menu online indisponível")
    products = await db.scalars(
        select(ParkingConvenienceProduct)
        .where(
            ParkingConvenienceProduct.parking_id == parking_id,
            ParkingConvenienceProduct.is_active.is_(True),
        )
        .order_by(ParkingConvenienceProduct.category, ParkingConvenienceProduct.name)
    )
    return {
        "parking": {"id": parking.id, "name": parking.name, "city": parking.city},
        "settings": _settings_payload(row),
        "products": [_payload(item) for item in products.all()],
    }


@router.post("/{parking_id}/conveniences/{product_id}/image")
async def upload_convenience_product_image(
    parking_id: str,
    product_id: str,
    file: UploadFile = File(...),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Store a product photo in the persistent volume and return its API URL."""
    await _unit(db, parking_id, current_user)
    await _ensure_access(db, current_user, mutate=True, operator_permission="convenience.edit")
    item = await db.scalar(select(ParkingConvenienceProduct).where(
        ParkingConvenienceProduct.id == product_id,
        ParkingConvenienceProduct.parking_id == parking_id,
    ))
    if item is None:
        raise HTTPException(status_code=404, detail="Produto não encontrado")
    suffix = Path(file.filename or "").suffix.lower()
    if suffix not in {".jpg", ".jpeg", ".png", ".webp"}:
        raise HTTPException(status_code=415, detail="A foto deve estar em JPG, PNG ou WEBP")
    content = await file.read()
    if len(content) > 8 * 1024 * 1024:
        raise HTTPException(status_code=413, detail="A foto deve ter no máximo 8 MB")
    folder = Path("/app/storage/convenience_products") / parking_id
    folder.mkdir(parents=True, exist_ok=True)
    name = f"{product_id}-{uuid4().hex}{suffix}"
    (folder / name).write_bytes(content)
    item.image_url = f"/api/public/convenience-products/{product_id}/image/{name}"
    await db.commit()
    return {"image_url": item.image_url}


@router.get("/public/convenience-products/{product_id}/image/{name}", include_in_schema=False)
async def read_convenience_product_image(product_id: str, name: str, db: AsyncSession = Depends(get_db)):
    item = await db.scalar(select(ParkingConvenienceProduct).where(ParkingConvenienceProduct.id == product_id))
    if item is None:
        raise HTTPException(status_code=404, detail="Produto não encontrado")
    path = Path("/app/storage/convenience_products") / item.parking_id / name
    if not path.exists() or path.name != name:
        raise HTTPException(status_code=404, detail="Foto não encontrada")
    return FileResponse(path)


def _settings_payload(row: ParkingConvenienceSettings) -> dict:
    return {
        "parking_id": row.parking_id,
        "service_type": row.service_type,
        "service_unit_id": row.service_unit_id or row.parking_id,
        "menu_enabled": row.menu_enabled,
        "cover_charge_enabled": row.cover_charge_enabled,
        "cover_charge_required": row.cover_charge_required,
        "cover_charge": row.cover_charge,
        "waiter_service_enabled": row.waiter_service_enabled,
        "waiter_service_required": row.waiter_service_required,
        "waiter_service_percent": row.waiter_service_percent,
        "waiter_pix_key": row.waiter_pix_key,
        "tips_enabled": row.tips_enabled,
        "tip_food_enabled": row.tip_food_enabled,
        "tip_service_enabled": row.tip_service_enabled,
    }


@router.post("/{parking_id}/convenience-categories", status_code=201)
async def create_convenience_category(
    parking_id: str,
    data: ConvenienceCategoryInput,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _unit(db, parking_id, current_user)
    await _ensure_access(db, current_user, mutate=True)
    existing = await db.scalar(select(ParkingConvenienceCategory).where(
        ParkingConvenienceCategory.tenant_id == current_user.tenant_id,
        ParkingConvenienceCategory.name == data.name.strip(),
        ParkingConvenienceCategory.subcategory == (data.subcategory.strip() if data.subcategory else None),
        ParkingConvenienceCategory.is_active.is_(True),
    ))
    if existing is not None:
        return {"id": existing.id, "name": existing.name, "subcategory": existing.subcategory}
    row = ParkingConvenienceCategory(
        tenant_id=current_user.tenant_id,
        name=data.name.strip(),
        subcategory=data.subcategory.strip() if data.subcategory else None,
    )
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return {"id": row.id, "name": row.name, "subcategory": row.subcategory}


@router.post("/{parking_id}/convenience-sales", status_code=201)
async def create_convenience_sale(
    parking_id: str,
    data: ConvenienceSaleInput,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _unit(db, parking_id, current_user)
    await _ensure_access(db, current_user)
    _require_operator_permission(current_user, 'convenience.sell')
    if data.payment_method not in {"cash", "pix", "credit_card", "debit_card"}:
        raise HTTPException(status_code=422, detail="Forma de pagamento inválida")
    product_ids = [item.product_id for item in data.items]
    products = (await db.scalars(select(ParkingConvenienceProduct).where(
        ParkingConvenienceProduct.id.in_(product_ids),
        ParkingConvenienceProduct.parking_id == parking_id,
        ParkingConvenienceProduct.is_active.is_(True),
    ))).all()
    by_id = {product.id: product for product in products}
    if len(by_id) != len(set(product_ids)):
        raise HTTPException(status_code=404, detail="Produto não encontrado ou inativo")
    total = 0.0
    total_discount = 0.0
    sale_items: list[ParkingConvenienceSaleItem] = []
    for item in data.items:
        if item.discount_percent > 0:
            _require_operator_permission(current_user, 'convenience.discount')
        product = by_id[item.product_id]
        if product.stock_quantity is not None and product.stock_quantity < item.quantity:
            raise HTTPException(status_code=409, detail=f"Estoque insuficiente para {product.name}")
        base_line = round(float(product.price) * item.quantity, 2)
        discount_amount = round(base_line * (item.discount_percent / 100.0), 2) if item.discount_percent > 0 else 0.0
        line_total = round(base_line - discount_amount, 2)
        total += line_total
        total_discount += discount_amount
        sale_items.append(ParkingConvenienceSaleItem(
            product_id=product.id,
            quantity=item.quantity,
            unit_price=product.price,
            total_price=line_total,
            discount_percent=item.discount_percent,
            discount_amount=discount_amount,
        ))
    cash_received = data.cash_received
    if data.payment_method == "cash" and (cash_received is None or cash_received < total):
        raise HTTPException(status_code=422, detail="Informe dinheiro recebido suficiente para a venda")
    change = round((cash_received or 0) - total, 2) if data.payment_method == "cash" else 0
    sale = ParkingConvenienceSale(
        tenant_id=current_user.tenant_id,
        parking_id=parking_id, service_type="parking", service_unit_id=parking_id,
        operator_id=current_user.id,
        payment_method=data.payment_method,
        total_amount=round(total, 2),
        discount_total=round(total_discount, 2),
        cash_received=cash_received,
        change_amount=change,
        status="completed",
        customer_cpf=data.customer_cpf.strip() if data.customer_cpf else None,
    )
    db.add(sale)
    await db.flush()
    for item in sale_items:
        item.sale_id = sale.id
        db.add(item)
    for item in data.items:
        product = by_id[item.product_id]
        if product.stock_quantity is not None:
            product.stock_quantity -= item.quantity
    await db.commit()
    # Server defaults such as created_at may be expired after commit in
    # async SQLAlchemy. Refresh before reading them for the receipt to avoid
    # a MissingGreenlet lazy load.
    await db.refresh(sale)
    return {
        "id": sale.id,
        "total_amount": sale.total_amount,
        "discount_total": sale.discount_total,
        "payment_method": sale.payment_method,
        "cash_received": sale.cash_received,
        "change_amount": sale.change_amount,
        "customer_cpf": sale.customer_cpf,
        "status": sale.status,
        "receipt": {
            "number": sale.id,
            "issued_at": sale.created_at.isoformat() if sale.created_at else None,
            "is_fiscal": False,
            "customer_cpf": sale.customer_cpf,
        },
        "items": [
            {
                "product_id": item.product_id,
                "quantity": item.quantity,
                "discount_percent": item.discount_percent,
                "discount_amount": item.discount_amount,
            }
            for item in sale_items
        ],
    }


@router.post("/{parking_id}/convenience-orders", status_code=201)
async def create_convenience_order(
    parking_id: str,
    data: ConvenienceOrderInput,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _unit(db, parking_id, current_user)
    await _ensure_access(db, current_user)
    _require_operator_permission(current_user, "convenience.sell")
    product_ids = [item.product_id for item in data.items]
    products = (await db.scalars(select(ParkingConvenienceProduct).where(
        ParkingConvenienceProduct.id.in_(product_ids),
        ParkingConvenienceProduct.parking_id == parking_id,
        ParkingConvenienceProduct.is_active.is_(True),
    ))).all()
    by_id = {product.id: product for product in products}
    if len(by_id) != len(set(product_ids)):
        raise HTTPException(status_code=404, detail="Produto não encontrado ou inativo")
    subtotal = 0.0
    order_items: list[ParkingConvenienceOrderItem] = []
    for item in data.items:
        product = by_id[item.product_id]
        line_total = round(float(product.price) * item.quantity, 2)
        subtotal += line_total
        order_items.append(ParkingConvenienceOrderItem(
            product_id=product.id,
            quantity=item.quantity,
            unit_price=product.price,
            total_price=line_total,
        ))
    settings = await db.scalar(select(ParkingConvenienceSettings).where(
        ParkingConvenienceSettings.parking_id == parking_id,
    ))
    # Optional charges are selected only at closing. Required charges are
    # applied automatically by the payment endpoint, not when opening.
    cover = 0.0
    waiter = 0.0
    order = ParkingConvenienceOrder(
        tenant_id=current_user.tenant_id,
        parking_id=parking_id, service_type="parking", service_unit_id=parking_id,
        operator_id=current_user.id,
        customer_user_id=data.customer_user_id,
        customer_name=data.customer_name.strip() if data.customer_name else None,
        customer_cpf=data.customer_cpf.strip() if data.customer_cpf else None,
        customer_phone=data.customer_phone.strip() if data.customer_phone else None,
        table_name=data.table_name.strip() if data.table_name else None,
        reservation_id=data.reservation_id,
        subtotal=round(subtotal, 2),
        cover_amount=round(cover, 2),
        waiter_service_amount=round(waiter, 2),
        total_amount=round(subtotal + cover + waiter, 2),
        cover_selected=False,
        waiter_service_selected=False,
    )
    db.add(order)
    await db.flush()
    for item in order_items:
        item.order_id = order.id
        db.add(item)
    await db.commit()
    await db.refresh(order)
    return await _order_payload(db, order)


@router.get("/{parking_id}/convenience-orders")
async def list_convenience_orders(
    parking_id: str,
    status: str | None = None,
    customer_cpf: str | None = None,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _unit(db, parking_id, current_user)
    await _ensure_access(db, current_user)
    _require_operator_permission(current_user, "convenience.view")
    query = select(ParkingConvenienceOrder).where(
        ParkingConvenienceOrder.parking_id == parking_id,
    ).order_by(ParkingConvenienceOrder.created_at.desc())
    if status in {"open", "closed", "paid", "cancelled"}:
        query = query.where(ParkingConvenienceOrder.status == status)
    if customer_cpf:
        term = customer_cpf.strip()
        query = query.where(or_(
            ParkingConvenienceOrder.customer_cpf == term,
            ParkingConvenienceOrder.table_name == term,
        ))
    orders = await db.scalars(query.limit(100))
    return [await _order_payload(db, order) for order in orders.all()]


@router.post("/{parking_id}/convenience-orders/{order_id}/items")
async def append_convenience_order_items(
    parking_id: str,
    order_id: str,
    data: ConvenienceOrderInput,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Let staff append items to an existing open tab found by CPF/table."""
    await _unit(db, parking_id, current_user)
    await _ensure_access(db, current_user)
    _require_operator_permission(current_user, "convenience.sell")
    order = await db.scalar(select(ParkingConvenienceOrder).where(
        ParkingConvenienceOrder.id == order_id,
        ParkingConvenienceOrder.parking_id == parking_id,
    ))
    if order is None:
        raise HTTPException(status_code=404, detail="Comanda não encontrada")
    if order.status != "open":
        raise HTTPException(status_code=409, detail="Somente comandas abertas podem receber itens")
    products = (await db.scalars(select(ParkingConvenienceProduct).where(
        ParkingConvenienceProduct.parking_id == parking_id,
        ParkingConvenienceProduct.id.in_([item.product_id for item in data.items]),
        ParkingConvenienceProduct.is_active.is_(True),
    ))).all()
    by_id = {product.id: product for product in products}
    if len(by_id) != len({item.product_id for item in data.items}):
        raise HTTPException(status_code=404, detail="Produto indisponível")
    for requested in data.items:
        product = by_id[requested.product_id]
        total = round(float(product.price) * requested.quantity, 2)
        db.add(ParkingConvenienceOrderItem(
            order_id=order.id, product_id=product.id,
            quantity=requested.quantity, unit_price=product.price,
            total_price=total,
        ))
        order.subtotal += total
    order.total_amount = round(order.subtotal, 2)
    await db.commit()
    await db.refresh(order)
    return await _order_payload(db, order)


@router.post("/{parking_id}/convenience-orders/{order_id}/workflow")
async def update_convenience_order_workflow(
    parking_id: str,
    order_id: str,
    data: ConvenienceWorkflowInput,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Advance the kitchen/bar queue without changing payment state."""
    await _unit(db, parking_id, current_user)
    await _ensure_access(db, current_user)
    _require_operator_permission(current_user, "convenience.sell")
    order = await db.scalar(select(ParkingConvenienceOrder).where(
        ParkingConvenienceOrder.id == order_id,
        ParkingConvenienceOrder.parking_id == parking_id,
    ))
    if order is None:
        raise HTTPException(status_code=404, detail="Comanda não encontrada")
    transitions = {
        "new": {"accept": "accepted", "reject": "rejected"},
        "accepted": {"preparing": "preparing", "reject": "rejected"},
        "preparing": {"ready": "ready"},
        "ready": {"served": "served"},
        "served": {},
        "rejected": {},
    }
    target = transitions.get(order.fulfillment_status, {}).get(data.action)
    if target is None:
        raise HTTPException(status_code=409, detail="Ação não disponível para o status atual da comanda")
    if data.action == "reject" and not (data.reason and data.reason.strip()):
        raise HTTPException(status_code=422, detail="Informe o motivo da recusa")
    items = (await db.scalars(select(ParkingConvenienceOrderItem).where(
        ParkingConvenienceOrderItem.order_id == order.id,
    ))).all()
    if data.action == "served" and data.item_ids:
        selected = set(data.item_ids)
        if not selected.issubset({item.id for item in items}):
            raise HTTPException(status_code=422, detail="Item inválido para esta comanda")
        for item in items:
            if item.id in selected:
                item.fulfillment_status = "served"
        if any(item.fulfillment_status != "served" for item in items):
            target = "ready"
    elif data.action == "served":
        for item in items:
            item.fulfillment_status = "served"
    elif data.action == "preparing":
        for item in items:
            item.fulfillment_status = "preparing"
    elif data.action == "ready":
        for item in items:
            item.fulfillment_status = "ready"
    order.fulfillment_status = target
    order.fulfillment_rejection_reason = data.reason.strip() if data.reason else None
    await db.commit()
    await db.refresh(order)
    return await _order_payload(db, order)


@router.post("/{parking_id}/convenience-orders/{order_id}/pay")
async def pay_convenience_order(
    parking_id: str,
    order_id: str,
    data: ConvenienceOrderPaymentInput,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _unit(db, parking_id, current_user)
    await _ensure_access(db, current_user)
    _require_operator_permission(current_user, "convenience.sell")
    order = await db.scalar(select(ParkingConvenienceOrder).where(
        ParkingConvenienceOrder.id == order_id,
        ParkingConvenienceOrder.parking_id == parking_id,
    ))
    if order is None:
        raise HTTPException(status_code=404, detail="Comanda não encontrada")
    if order.status != "closed":
        raise HTTPException(status_code=409, detail="Feche a comanda antes de registrar o pagamento")
    if data.payment_method not in {"cash", "pix", "credit_card", "debit_card"}:
        raise HTTPException(status_code=422, detail="Forma de pagamento inválida")
    items = (await db.scalars(select(ParkingConvenienceOrderItem).where(
        ParkingConvenienceOrderItem.order_id == order.id,
    ))).all()
    products = (await db.scalars(select(ParkingConvenienceProduct).where(
        ParkingConvenienceProduct.id.in_([item.product_id for item in items]),
        ParkingConvenienceProduct.parking_id == parking_id,
        ParkingConvenienceProduct.is_active.is_(True),
    ))).all()
    by_id = {product.id: product for product in products}
    settings = await db.scalar(select(ParkingConvenienceSettings).where(
        ParkingConvenienceSettings.parking_id == parking_id,
    ))
    include_cover = bool(data.include_cover or (settings and settings.cover_charge_required))
    include_waiter = bool(data.include_waiter_service or (settings and settings.waiter_service_required))
    if include_cover and (not settings or not settings.cover_charge_enabled):
        raise HTTPException(status_code=422, detail="Couvert não está habilitado nesta unidade")
    if include_waiter and (not settings or not settings.waiter_service_enabled):
        raise HTTPException(status_code=422, detail="Taxa de serviço não está habilitada nesta unidade")
    if data.tip_amount > 0 and (not settings or not settings.tips_enabled):
        raise HTTPException(status_code=422, detail="Gorjeta não está habilitada nesta unidade")
    if data.tip_food_amount > 0 and (not settings or not settings.tip_food_enabled):
        raise HTTPException(status_code=422, detail="Gorjeta de cozinha não está habilitada")
    if data.tip_service_amount > 0 and (not settings or not settings.tip_service_enabled):
        raise HTTPException(status_code=422, detail="Gorjeta de atendimento não está habilitada")
    if round(data.tip_food_amount + data.tip_service_amount, 2) != round(data.tip_amount, 2):
        raise HTTPException(status_code=422, detail="Divisão da gorjeta inválida")
    for item in items:
        product = by_id.get(item.product_id)
        if product is None:
            raise HTTPException(status_code=404, detail="Produto da comanda indisponível")
        if product.stock_quantity is not None and product.stock_quantity < item.quantity:
            raise HTTPException(status_code=409, detail=f"Estoque insuficiente para {product.name}")
    cover_amount = settings.cover_charge if include_cover and settings else 0.0
    waiter_amount = round(order.subtotal * settings.waiter_service_percent / 100, 2) if include_waiter and settings else 0.0
    order.cover_selected = include_cover
    order.waiter_service_selected = include_waiter
    order.cover_amount = round(cover_amount, 2)
    order.waiter_service_amount = round(waiter_amount, 2)
    order.tip_amount = round(data.tip_amount, 2)
    order.tip_food_amount = round(data.tip_food_amount, 2)
    order.tip_service_amount = round(data.tip_service_amount, 2)
    order.tip_reason = data.tip_reason.strip() if data.tip_reason else None
    order.tip_food_rating = data.tip_food_rating
    order.tip_service_rating = data.tip_service_rating
    order.tip_space_rating = data.tip_space_rating
    order.tip_split_mode = (
        "waiter" if order.tip_service_amount > 0 and order.tip_food_amount == 0
        else "company" if order.tip_food_amount > 0 and order.tip_service_amount == 0
        else "split" if order.tip_amount > 0 else None
    )
    order.total_amount = round(order.subtotal + cover_amount + waiter_amount + order.tip_amount, 2)
    if data.payment_method == "cash" and (data.cash_received is None or data.cash_received < order.total_amount):
        raise HTTPException(status_code=422, detail="Informe dinheiro recebido suficiente para a comanda")
    order.payment_method = data.payment_method
    order.payment_location = data.payment_location
    order.cash_received = data.cash_received
    order.change_amount = round((data.cash_received or 0) - order.total_amount, 2) if data.payment_method == "cash" else 0
    order.status = "paid"
    order.paid_at = datetime.utcnow()
    for item in items:
        product = by_id[item.product_id]
        if product.stock_quantity is not None:
            product.stock_quantity -= item.quantity
    await db.commit()
    await db.refresh(order)
    return await _order_payload(db, order)


@router.post("/{parking_id}/convenience-orders/{order_id}/close")
async def close_convenience_order(
    parking_id: str,
    order_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _unit(db, parking_id, current_user)
    await _ensure_access(db, current_user)
    _require_operator_permission(current_user, "convenience.sell")
    order = await db.scalar(select(ParkingConvenienceOrder).where(
        ParkingConvenienceOrder.id == order_id,
        ParkingConvenienceOrder.parking_id == parking_id,
    ))
    if order is None:
        raise HTTPException(status_code=404, detail="Comanda não encontrada")
    if order.status == "closed":
        return await _order_payload(db, order)
    if order.status != "open":
        raise HTTPException(status_code=409, detail="Somente comandas abertas podem ser fechadas")
    order.status = "closed"
    order.closed_at = datetime.utcnow()
    order.closed_by_id = current_user.id
    order.closure_source = "operator"
    await db.commit()
    await db.refresh(order)
    return await _order_payload(db, order)


@router.post("/{parking_id}/convenience-orders/{order_id}/whatsapp-link")
async def convenience_order_whatsapp_link(
    parking_id: str,
    order_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _unit(db, parking_id, current_user)
    await _ensure_access(db, current_user)
    _require_operator_permission(current_user, "convenience.view")
    order = await db.scalar(select(ParkingConvenienceOrder).where(
        ParkingConvenienceOrder.id == order_id,
        ParkingConvenienceOrder.parking_id == parking_id,
    ))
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


async def _order_payload(db: AsyncSession, order: ParkingConvenienceOrder) -> dict:
    items = await db.scalars(select(ParkingConvenienceOrderItem).where(
        ParkingConvenienceOrderItem.order_id == order.id,
    ))
    return {
        "id": order.id,
        "parking_id": order.parking_id,
        "service_type": order.service_type,
        "service_unit_id": order.service_unit_id or order.parking_id,
        "customer_user_id": order.customer_user_id,
        "customer_name": order.customer_name,
        "customer_cpf": order.customer_cpf,
        "customer_phone": order.customer_phone,
        "table_name": order.table_name,
        "reservation_id": order.reservation_id,
        "status": order.status,
        "fulfillment_status": order.fulfillment_status,
        "fulfillment_rejection_reason": order.fulfillment_rejection_reason,
        "payment_method": order.payment_method,
        "subtotal": order.subtotal,
        "cover_amount": order.cover_amount,
        "waiter_service_amount": order.waiter_service_amount,
        "cover_selected": order.cover_selected,
        "waiter_service_selected": order.waiter_service_selected,
        "tip_amount": order.tip_amount,
        "tip_food_amount": order.tip_food_amount,
        "tip_service_amount": order.tip_service_amount,
        "tip_reason": order.tip_reason,
        "tip_food_rating": order.tip_food_rating,
        "tip_service_rating": order.tip_service_rating,
        "tip_space_rating": order.tip_space_rating,
        "tip_split_mode": order.tip_split_mode,
        "total_amount": order.total_amount,
        "cash_received": order.cash_received,
        "change_amount": order.change_amount,
        "created_at": order.created_at.isoformat() if order.created_at else None,
        "closed_at": order.closed_at.isoformat() if order.closed_at else None,
        "closed_by_id": order.closed_by_id,
        "closure_source": order.closure_source,
        "whatsapp_sent_at": order.whatsapp_sent_at.isoformat() if order.whatsapp_sent_at else None,
        "paid_at": order.paid_at.isoformat() if order.paid_at else None,
        "items": [
            {
                "id": item.id,
                "product_id": item.product_id,
                "quantity": item.quantity,
                "unit_price": item.unit_price,
                "total_price": item.total_price,
                "fulfillment_status": item.fulfillment_status,
            }
            for item in items.all()
        ],
    }


@router.get("/{parking_id}/convenience-sales")
async def list_convenience_sales(
    parking_id: str,
    limit: int = 50,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _unit(db, parking_id, current_user)
    await _ensure_access(db, current_user)
    _require_operator_permission(current_user, 'convenience.view')

    sales = (await db.scalars(
        select(ParkingConvenienceSale)
        .where(
            ParkingConvenienceSale.parking_id == parking_id,
            ParkingConvenienceSale.tenant_id == current_user.tenant_id,
        )
        .options(
            selectinload(ParkingConvenienceSale.items).selectinload(ParkingConvenienceSaleItem.product)
        )
        .order_by(desc(ParkingConvenienceSale.created_at))
        .limit(min(limit, 100))
    )).all()

    return [
        {
            "id": s.id,
            "created_at": s.created_at.isoformat() if s.created_at else None,
            "status": s.status,
            "payment_method": s.payment_method,
            "total_amount": s.total_amount,
            "discount_total": s.discount_total,
            "cash_received": s.cash_received,
            "change_amount": s.change_amount,
            "customer_cpf": s.customer_cpf,
            "operator_id": s.operator_id,
            "cancelled_at": s.cancelled_at.isoformat() if s.cancelled_at else None,
            "cancel_reason": s.cancel_reason,
            "items": [
                {
                    "id": it.id,
                    "product_id": it.product_id,
                    "product_name": it.product.name if it.product else "Produto",
                    "quantity": it.quantity,
                    "unit_price": it.unit_price,
                    "total_price": it.total_price,
                    "discount_percent": it.discount_percent,
                    "discount_amount": it.discount_amount,
                }
                for it in s.items
            ],
        }
        for s in sales
    ]


@router.post("/{parking_id}/convenience-sales/{sale_id}/cancel")
async def cancel_convenience_sale(
    parking_id: str,
    sale_id: str,
    data: CancelSaleInput,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _unit(db, parking_id, current_user)
    await _ensure_access(db, current_user)

    user_perms = _user_permissions(current_user)
    if current_user.role == UserRoleEnum.OPERATOR and "convenience.sales.cancel" not in user_perms:
        if not data.manager_password:
            raise HTTPException(
                status_code=403,
                detail="Operador sem permissão de cancelamento. Informe a senha de um gestor.",
            )
        managers = (await db.scalars(
            select(User).where(
                User.tenant_id == current_user.tenant_id,
                User.role == UserRoleEnum.PARTNER_MANAGER,
                User.is_active.is_(True),
            )
        )).all()
        authorized = any(verify_password(data.manager_password, m.password_hash) for m in managers if m.password_hash)
        if not authorized:
            raise HTTPException(status_code=403, detail="Senha de gestor inválida.")

    sale = await db.scalar(
        select(ParkingConvenienceSale)
        .where(
            ParkingConvenienceSale.id == sale_id,
            ParkingConvenienceSale.parking_id == parking_id,
            ParkingConvenienceSale.tenant_id == current_user.tenant_id,
        )
        .options(selectinload(ParkingConvenienceSale.items))
    )
    if sale is None:
        raise HTTPException(status_code=404, detail="Venda não encontrada")
    if sale.status == "cancelled":
        raise HTTPException(status_code=409, detail="Esta venda já está cancelada")

    # Estorno de estoque
    for it in sale.items:
        prod = await db.scalar(
            select(ParkingConvenienceProduct).where(ParkingConvenienceProduct.id == it.product_id)
        )
        if prod and prod.stock_quantity is not None:
            prod.stock_quantity += it.quantity

    sale.status = "cancelled"
    sale.cancelled_at = datetime.utcnow()
    sale.cancelled_by_id = current_user.id
    sale.cancel_reason = data.reason.strip()

    await db.commit()
    await db.refresh(sale)
    return {
        "id": sale.id,
        "status": sale.status,
        "cancelled_at": sale.cancelled_at.isoformat() if sale.cancelled_at else None,
        "cancel_reason": sale.cancel_reason,
        "message": "Venda cancelada com sucesso e estoque estornado.",
    }


@router.post("/{parking_id}/conveniences", status_code=201)
async def create_convenience(
    parking_id: str,
    data: ConvenienceProductInput,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _unit(db, parking_id, current_user)
    await _ensure_access(db, current_user, mutate=True, operator_permission="convenience.edit")
    item = ParkingConvenienceProduct(
        parking_id=parking_id, service_type="parking", service_unit_id=parking_id,
        **data.model_dump()
    )
    db.add(item)
    await db.commit()
    await db.refresh(item)
    return _payload(item)


@router.put("/{parking_id}/conveniences/{product_id}")
async def update_convenience(
    parking_id: str,
    product_id: str,
    data: ConvenienceProductInput,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _unit(db, parking_id, current_user)
    await _ensure_access(db, current_user, mutate=True, operator_permission="convenience.edit")
    item = await db.scalar(
        select(ParkingConvenienceProduct).where(
            ParkingConvenienceProduct.id == product_id,
            ParkingConvenienceProduct.parking_id == parking_id,
        )
    )
    if item is None:
        raise HTTPException(status_code=404, detail="Produto não encontrado")
    for key, value in data.model_dump().items():
        setattr(item, key, value)
    await db.commit()
    await db.refresh(item)
    return _payload(item)


@router.delete("/{parking_id}/conveniences/{product_id}", status_code=204)
async def deactivate_convenience(
    parking_id: str,
    product_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _unit(db, parking_id, current_user)
    await _ensure_access(db, current_user, mutate=True, operator_permission="convenience.delete")
    item = await db.scalar(
        select(ParkingConvenienceProduct).where(
            ParkingConvenienceProduct.id == product_id,
            ParkingConvenienceProduct.parking_id == parking_id,
        )
    )
    if item is None:
        raise HTTPException(status_code=404, detail="Produto não encontrado")
    item.is_active = False
    await db.commit()


@router.post("/{parking_id}/cash-bleed", status_code=201)
async def create_convenience_bleed(
    parking_id: str,
    data: ConvenienceBleedInput,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Record a cash bleed (sangria) at the convenience POS."""
    await _unit(db, parking_id, current_user)
    await _ensure_access(db, current_user)
    _require_operator_permission(current_user, 'cash.manage')

    session = await db.scalar(select(PartnerCashSession).where(
        PartnerCashSession.operator_id == current_user.id,
        PartnerCashSession.status == "open",
    ).order_by(desc(PartnerCashSession.opened_at)))

    bleed = PartnerCashBleed(
        tenant_id=current_user.tenant_id,
        parking_id=parking_id,
        cash_session_id=session.id if session else None,
        operator_id=current_user.id,
        operator_name=current_user.name,
        target_type="convenience",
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
        "operator_id": bleed.operator_id,
        "operator_name": bleed.operator_name,
        "amount": bleed.amount,
        "reason": bleed.reason,
        "created_at": bleed.created_at.isoformat() if bleed.created_at else None,
        "receipt": {
            "title": "COMPROVANTE DE SANGRIA DE CAIXA - CONVENIÊNCIA",
            "is_fiscal": False,
            "operator": bleed.operator_name,
            "amount": bleed.amount,
            "reason": bleed.reason,
            "timestamp": bleed.created_at.isoformat() if bleed.created_at else None,
        },
    }


@router.get("/{parking_id}/cash-bleeds")
async def list_convenience_bleeds(
    parking_id: str,
    limit: int = 50,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    await _unit(db, parking_id, current_user)
    await _ensure_access(db, current_user)
    _require_operator_permission(current_user, 'convenience.view')

    bleeds = (await db.scalars(
        select(PartnerCashBleed)
        .where(
            PartnerCashBleed.parking_id == parking_id,
            PartnerCashBleed.tenant_id == current_user.tenant_id,
            PartnerCashBleed.target_type == "convenience",
        )
        .order_by(desc(PartnerCashBleed.created_at))
        .limit(limit)
    )).all()

    return [
        {
            "id": b.id,
            "operator_id": b.operator_id,
            "operator_name": b.operator_name,
            "amount": b.amount,
            "reason": b.reason,
            "notes": b.notes,
            "created_at": b.created_at.isoformat() if b.created_at else None,
        }
        for b in bleeds
    ]
