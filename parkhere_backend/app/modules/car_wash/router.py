import json
from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_db
from app.core.dependencies import get_current_user
from app.modules.users.models.user_model import User
from app.modules.users.models.user_model_role_enum import UserRoleEnum
from .models import CarWashService, CarWashUnit

router = APIRouter(prefix="/car-wash", tags=["Car wash"])


class UnitCreate(BaseModel):
    name: str = Field(min_length=2, max_length=160)
    parent_unit_id: str | None = None
    address: str | None = None
    city: str | None = None
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)
    operating_hours: dict = Field(default_factory=dict)


class ServiceCreate(BaseModel):
    unit_id: str
    name: str = Field(min_length=2, max_length=160)
    description: str | None = None
    small_vehicle_price: float = Field(default=0, ge=0)
    medium_vehicle_price: float = Field(default=0, ge=0)
    large_vehicle_price: float = Field(default=0, ge=0)
    truck_vehicle_price: float = Field(default=0, ge=0)
    duration_minutes: int | None = Field(default=None, ge=1)


def _unit_payload(row: CarWashUnit) -> dict:
    return {"id": row.id, "tenant_id": row.tenant_id, "name": row.name, "address": row.address,
            "city": row.city, "latitude": row.latitude, "longitude": row.longitude,
            "operating_hours": json.loads(row.operating_hours or "{}"), "is_active": row.is_active}


def _service_payload(row: CarWashService) -> dict:
    return {"id": row.id, "unit_id": row.unit_id, "name": row.name, "description": row.description,
            "prices": {"small": row.small_vehicle_price, "medium": row.medium_vehicle_price,
                        "large": row.large_vehicle_price, "truck": row.truck_vehicle_price},
            "duration_minutes": row.duration_minutes, "is_active": row.is_active}


async def _unit_for_user(unit_id: str, db: AsyncSession, user: User) -> CarWashUnit:
    row = await db.scalar(select(CarWashUnit).where(CarWashUnit.id == unit_id, CarWashUnit.is_active.is_(True)))
    if row is None or (user.role not in {UserRoleEnum.CUSTOMER, UserRoleEnum.SUPER_ADMIN} and row.tenant_id != user.tenant_id):
        raise HTTPException(status_code=404, detail="Lava-jato não encontrado")
    return row


@router.get("/units")
async def list_units(city: str | None = Query(default=None), db: AsyncSession = Depends(get_db)):
    stmt = select(CarWashUnit).where(CarWashUnit.is_active.is_(True))
    if city:
        stmt = stmt.where(CarWashUnit.city.ilike(city.strip()))
    return [_unit_payload(row) for row in (await db.scalars(stmt.order_by(CarWashUnit.name))).all()]


@router.get("/units/{unit_id}/services")
async def list_services(unit_id: str, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    await _unit_for_user(unit_id, db, current_user)
    rows = await db.scalars(select(CarWashService).where(CarWashService.unit_id == unit_id, CarWashService.is_active.is_(True)).order_by(CarWashService.name))
    return [_service_payload(row) for row in rows.all()]


@router.post("/units", status_code=201)
async def create_unit(data: UnitCreate, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN} or not current_user.tenant_id:
        raise HTTPException(status_code=403, detail="Somente o gestor pode cadastrar o lava-jato")
    row = CarWashUnit(tenant_id=current_user.tenant_id, operating_hours=json.dumps(data.operating_hours), **data.model_dump(exclude={"operating_hours"}))
    db.add(row); await db.commit(); await db.refresh(row)
    return _unit_payload(row)


@router.post("/services", status_code=201)
async def create_service(data: ServiceCreate, db: AsyncSession = Depends(get_db), current_user: User = Depends(get_current_user)):
    unit = await _unit_for_user(data.unit_id, db, current_user)
    if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN} or unit.tenant_id != current_user.tenant_id:
        raise HTTPException(status_code=403, detail="Somente o gestor pode cadastrar serviços")
    row = CarWashService(**data.model_dump()); db.add(row); await db.commit(); await db.refresh(row)
    return _service_payload(row)
