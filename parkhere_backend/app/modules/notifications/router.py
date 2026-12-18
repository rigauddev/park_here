from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_db
from app.core.dependencies import get_current_user
from app.core.config import settings
from app.core.push_service import PushService
from app.modules.users.models.user_model import User
from app.modules.users.models.user_model_role_enum import UserRoleEnum

from .models import Notification, PushDeviceToken

router = APIRouter(prefix="/notifications", tags=["Notifications"])


class DeviceTokenInput(BaseModel):
    token: str = Field(min_length=20, max_length=512)
    platform: str = Field(default="unknown", pattern=r"^(android|ios|web|unknown)$")
    app_version: str | None = Field(default=None, max_length=40)
    device_label: str | None = Field(default=None, max_length=120)


class TestNotificationInput(BaseModel):
    user_id: str
    title: str = Field(min_length=1, max_length=120)
    body: str = Field(min_length=1, max_length=500)


@router.get("", status_code=200)
async def list_notifications(
    unread_only: bool = False,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    query = select(Notification).where(
        Notification.user_id == current_user.id,
        Notification.deleted_at.is_(None),
    ).order_by(Notification.created_at.desc()).limit(100)
    if unread_only:
        query = query.where(Notification.read_at.is_(None))
    rows = (await db.scalars(query)).all()
    return [{
        "id": row.id,
        "title": row.title,
        "body": row.body,
        "type": row.notification_type,
        "data": row.data,
        "read": row.read_at is not None,
        "created_at": row.created_at.isoformat() if row.created_at else None,
    } for row in rows]


@router.post("/{notification_id}/read", status_code=200)
async def mark_notification_read(
    notification_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    row = await db.scalar(select(Notification).where(
        Notification.id == notification_id,
        Notification.user_id == current_user.id,
        Notification.deleted_at.is_(None),
    ))
    if row is None:
        raise HTTPException(status_code=404, detail="Notificação não encontrada")
    row.read_at = datetime.now(timezone.utc)
    await db.commit()
    return {"id": row.id, "read": True}


@router.post("/devices", status_code=200)
async def register_device_token(
    data: DeviceTokenInput,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Register or refresh the current user's FCM/APNs token.

    Registration is provider-neutral. Delivery remains disabled while
    PUSH_ENABLED=false and will be added by the provider adapter later.
    """
    row = await db.scalar(select(PushDeviceToken).where(PushDeviceToken.token == data.token))
    if row is None:
        row = PushDeviceToken(
            user_id=current_user.id,
            tenant_id=current_user.tenant_id,
            token=data.token,
        )
        db.add(row)
    elif row.user_id != current_user.id:
        row.user_id = current_user.id
        row.tenant_id = current_user.tenant_id
    row.platform = data.platform
    row.app_version = data.app_version
    row.device_label = data.device_label
    row.is_active = True
    row.last_error = None
    await db.commit()
    await db.refresh(row)
    return {"id": row.id, "platform": row.platform, "active": row.is_active}


@router.delete("/devices/{token}", status_code=204)
async def deactivate_device_token(
    token: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    row = await db.scalar(select(PushDeviceToken).where(
        PushDeviceToken.token == token,
        PushDeviceToken.user_id == current_user.id,
    ))
    if row is None:
        raise HTTPException(status_code=404, detail="Dispositivo não encontrado")
    row.is_active = False
    row.deleted_at = datetime.now(timezone.utc)
    await db.commit()


@router.post("/test", status_code=200)
async def send_test_notification(
    data: TestNotificationInput,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    if current_user.role != UserRoleEnum.SUPER_ADMIN:
        raise HTTPException(status_code=403, detail="Somente o administrador pode testar notificações")
    delivered = await PushService.send_to_user(db, data.user_id, data.title, data.body, {"type": "test"})
    return {"delivered": delivered, "push_enabled": settings.PUSH_ENABLED}
