from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
from jose import jwt, JWTError
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select
from datetime import datetime

from app.core.config import settings
from app.core.database import get_db
from app.modules.users.models.user_model import User
from app.modules.users.models.user_model_role_enum import UserRoleEnum
from app.modules.tenants.models.tenant_models import Tenant, TenantStatusEnum

bearer_scheme = HTTPBearer(auto_error=True)


async def get_current_user(
    credentials: HTTPAuthorizationCredentials = Depends(bearer_scheme),
    db: AsyncSession = Depends(get_db),
):
    token = credentials.credentials
    try:
        payload = jwt.decode(token, settings.SECRET_KEY, algorithms=["HS256"])
        email: str = payload.get("sub")
        tenant_id: str | None = payload.get("tenant_id")
        role: str | None = payload.get("role")

        if not email:
            raise HTTPException(status_code=401, detail="Invalid token")
        if not role:
            raise HTTPException(status_code=401, detail="Token antigo ou incompleto. Faça login novamente.")

    except JWTError:
        raise HTTPException(status_code=401, detail="Invalid token")

    # Buscar usuário
    result = await db.execute(
        select(User).where(User.email == email)
    )
    user = result.scalar_one_or_none()

    if not user:
        raise HTTPException(status_code=401, detail="User not found")
    if not user.is_active or user.deleted_at is not None:
        raise HTTPException(status_code=403, detail="User account is inactive")

    # Role/tenant claims are part of the authorization boundary. In particular,
    # the platform administrator is intentionally global and has no tenant.
    if role != user.role.value:
        raise HTTPException(status_code=401, detail="Invalid token")
    if not tenant_id:
        if user.role == UserRoleEnum.SUPER_ADMIN and role == "super_admin":
            return user
        if user.role == UserRoleEnum.CUSTOMER and role == "customer":
            return user
        raise HTTPException(status_code=401, detail="Invalid token")

    if user.tenant_id != tenant_id:
        raise HTTPException(status_code=401, detail="Invalid token")

    result = await db.execute(select(Tenant).where(Tenant.id == tenant_id))
    tenant = result.scalar_one_or_none()

    if not tenant:
        raise HTTPException(status_code=403, detail="Tenant not found")

    if tenant.status == TenantStatusEnum.SUSPENDED:
        raise HTTPException(status_code=403, detail="Tenant suspended")

    if tenant.status == TenantStatusEnum.TRIAL:
        if tenant.trial_ends_at and tenant.trial_ends_at < datetime.utcnow():
            raise HTTPException(status_code=403, detail="Trial expired")

    return user

def require_role(required_roles: list):
    async def role_checker(user = Depends(get_current_user)):
        if user.role.value not in required_roles:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Insufficient permissions"
            )
        return user
    return role_checker
