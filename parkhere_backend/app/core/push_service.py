"""FCM HTTP v1 delivery adapter, disabled unless explicitly enabled."""

import json
import urllib.error
import urllib.request

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.modules.notifications.models import PushDeviceToken


class PushService:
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
