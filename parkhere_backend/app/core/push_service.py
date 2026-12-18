"""FCM HTTP v1 delivery adapter, disabled unless explicitly enabled."""

import json
import urllib.error
import urllib.request

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.modules.notifications.models import Notification, PushDeviceToken


class PushService:
    @classmethod
    async def notify_tenant_staff(
        cls,
        db: AsyncSession,
        tenant_id: str | None,
        title: str,
        body: str,
        notification_type: str = "reservation",
        data: dict[str, str] | None = None,
        exclude_user_id: str | None = None,
    ) -> int:
        """Notify partner managers/operators and persist it in their inbox."""
        from app.modules.users.models.user_model import User
        from app.modules.users.models.user_model_role_enum import UserRoleEnum

        if not tenant_id:
            return 0
        users = (await db.scalars(select(User).where(
            User.tenant_id == tenant_id,
            User.role.in_((UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR)),
            User.is_active.is_(True),
        ))).all()
        delivered = 0
        for user in users:
            if user.id == exclude_user_id:
                continue
            delivered += await cls.notify_user(
                db, user.id, tenant_id, title, body, notification_type, data
            )
        return delivered

    @classmethod
    async def notify_user(
        cls,
        db: AsyncSession,
        user_id: str,
        tenant_id: str | None,
        title: str,
        body: str,
        notification_type: str = "general",
        data: dict[str, str] | None = None,
    ) -> int:
        """Persist an in-app notification and deliver it when FCM is enabled."""
        row = Notification(
            user_id=user_id,
            tenant_id=tenant_id,
            title=title,
            body=body,
            notification_type=notification_type,
            data=json.dumps(data or {}, ensure_ascii=False),
        )
        db.add(row)
        await db.flush()
        return await cls.send_to_user(db, user_id, title, body, data)

    @staticmethod
    def _access_token() -> str | None:
        if not settings.PUSH_ENABLED or not settings.FCM_PROJECT_ID or not settings.FCM_SERVICE_ACCOUNT_JSON:
            return None
        try:
            from google.auth.transport.requests import Request
            from google.oauth2 import service_account

            info = json.loads(settings.FCM_SERVICE_ACCOUNT_JSON)
            credentials = service_account.Credentials.from_service_account_info(
                info,
                scopes=["https://www.googleapis.com/auth/firebase.messaging"],
            )
            credentials.refresh(Request())
            return credentials.token
        except Exception as error:
            print(f"FCM credentials unavailable: {type(error).__name__}")
            return None

    @classmethod
    async def send_to_user(cls, db: AsyncSession, user_id: str, title: str, body: str, data: dict[str, str] | None = None) -> int:
        access_token = cls._access_token()
        if not access_token:
            return 0
        rows = (await db.scalars(select(PushDeviceToken).where(
            PushDeviceToken.user_id == user_id,
            PushDeviceToken.is_active.is_(True),
            PushDeviceToken.deleted_at.is_(None),
        ))).all()
        delivered = 0
        for row in rows:
            ok, permanent_failure = cls._send_token(access_token, row.token, title, body, data or {})
            if ok:
                delivered += 1
            elif permanent_failure:
                row.is_active = False
                row.last_error = "token_invalid"
        if rows:
            await db.commit()
        return delivered

    @staticmethod
    def _send_token(access_token: str, token: str, title: str, body: str, data: dict[str, str]) -> tuple[bool, bool]:
        payload = json.dumps({
            "message": {
                "token": token,
                "notification": {"title": title, "body": body},
                "data": data,
            }
        }).encode("utf-8")
        request = urllib.request.Request(
            f"https://fcm.googleapis.com/v1/projects/{settings.FCM_PROJECT_ID}/messages:send",
            data=payload,
            headers={"Authorization": f"Bearer {access_token}", "Content-Type": "application/json; UTF-8"},
            method="POST",
        )
        try:
            with urllib.request.urlopen(request, timeout=10) as response:
                return 200 <= response.status < 300, False
        except urllib.error.HTTPError as error:
            return False, error.code == 404
        except (urllib.error.URLError, TimeoutError):
            return False, False
