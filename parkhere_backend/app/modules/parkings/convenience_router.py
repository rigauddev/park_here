from datetime import datetime
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field, field_validator
from sqlalchemy import desc, select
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
        "category": item.category,
        "category_id": item.category_id,
        "subcategory": item.subcategory,
        "name": item.name,
        "description": item.description,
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
    cover_charge: float = Field(default=0, ge=0, allow_inf_nan=False)
    waiter_service_enabled: bool = False
    waiter_service_percent: float = Field(default=10, ge=0, le=100, allow_inf_nan=False)


class SaleItemInput(BaseModel):
    product_id: str
    quantity: int = Field(ge=1, le=999)
    discount_percent: float = Field(default=0, ge=0, le=100)


class ConvenienceSaleInput(BaseModel):
    items: list[SaleItemInput] = Field(min_length=1)
    payment_method: str = "cash"
    cash_received: float | None = Field(default=None, ge=0, allow_inf_nan=False)
    customer_cpf: str | None = Field(default=None, max_length=14)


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
            "cover_charge": 0,
            "waiter_service_enabled": False,
            "waiter_service_percent": 10,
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
        row = ParkingConvenienceSettings(parking_id=parking_id)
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


def _settings_payload(row: ParkingConvenienceSettings) -> dict:
    return {
        "parking_id": row.parking_id,
        "menu_enabled": row.menu_enabled,
        "cover_charge_enabled": row.cover_charge_enabled,
        "cover_charge": row.cover_charge,
        "waiter_service_enabled": row.waiter_service_enabled,
        "waiter_service_percent": row.waiter_service_percent,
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
        parking_id=parking_id,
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
    item = ParkingConvenienceProduct(parking_id=parking_id, **data.model_dump())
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
