"""Shared customer onboarding for staff-created reservations.

Every service module uses this helper instead of implementing its own user
creation.  It creates a customer with a random temporary credential, sends an
expiring first-access link, and never returns or logs the temporary password.
"""

import html
import re
from datetime import datetime, timedelta, timezone
from urllib.parse import quote
from uuid import uuid4

from fastapi import HTTPException
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.core.email_service import EmailService
from app.core.mfa_service import create_first_access_token
from app.core.security import hash_password
from app.modules.users.models.user_model import User
from app.modules.users.models.user_model_role_enum import UserRoleEnum


class CustomerOnboardingService:
    @staticmethod
    def activation_url(customer: User) -> str:
        activation_token = create_first_access_token(customer.id)
        return f"{settings.PUBLIC_APP_URL.rstrip('/')}?activate_token={quote(activation_token, safe='')}"

    @staticmethod
    async def find_by_cpf(db: AsyncSession, cpf: str) -> User | None:
        digits = re.sub(r"\D", "", cpf)
        return await db.scalar(select(User).where(
            User.role == UserRoleEnum.CUSTOMER,
            User.deleted_at.is_(None),
            func.replace(func.replace(User.cpf, ".", ""), "-", "") == digits,
        ))

    @staticmethod
    async def find_by_email(db: AsyncSession, email: str) -> User | None:
        normalized = (email or "").strip().lower()
        if not normalized:
            return None
        return await db.scalar(select(User).where(
            User.role == UserRoleEnum.CUSTOMER,
            User.deleted_at.is_(None),
            User.email == normalized,
        ))

    @staticmethod
    def _activation_message(customer: User, source: str) -> tuple[str | None, bool]:
        activation_url = CustomerOnboardingService.activation_url(customer)
        delivered = EmailService.send_email(
            customer.email,
            "Ative seu acesso ao ServiceHub",
            (
                f"<p>Olá, {html.escape(customer.name)}.</p>"
                f"<p>Seu acesso foi preparado pelo serviço {html.escape(source)}. "
                "Defina sua senha em até 48 horas pelo link seguro abaixo:</p>"
                f'<p><a href="{html.escape(activation_url, quote=True)}">Ativar acesso e criar senha</a></p>'
                f"<p>Acesso web: <a href=\"{html.escape(settings.PUBLIC_APP_URL, quote=True)}\">{html.escape(settings.PUBLIC_APP_URL)}</a></p>"
                + (f'<p><a href="{html.escape(settings.ANDROID_DOWNLOAD_URL, quote=True)}">Baixar para Android</a></p>' if settings.ANDROID_DOWNLOAD_URL else "")
                + (f'<p><a href="{html.escape(settings.IOS_DOWNLOAD_URL, quote=True)}">Baixar para iPhone</a></p>' if settings.IOS_DOWNLOAD_URL else "")
            ),
        )
        return activation_url, bool(delivered)

    @staticmethod
    async def get_or_create(
        db: AsyncSession,
        *,
        name: str,
        cpf: str | None,
        email: str | None,
        phone: str | None,
        phone_is_whatsapp: bool = False,
        source: str = "ServiceHub",
    ) -> tuple[User | None, bool, str | None]:
        """Return ``(customer, created, delivery)``.

        Existing customers are matched by CPF first. New accounts require an
        e-mail because the first-access link is delivered there. A participant
        without e-mail remains valid as a reservation participant and can be
        associated later when the customer completes registration.
        """
        normalized_cpf = re.sub(r"\D", "", cpf or "") or None
        normalized_email = (email or "").strip().lower() or None
        normalized_phone = re.sub(r"\D", "", phone or "") or None
        customer = await CustomerOnboardingService.find_by_cpf(db, normalized_cpf) if normalized_cpf else None
        if customer is None and normalized_email:
            customer = await CustomerOnboardingService.find_by_email(db, normalized_email)
        if normalized_phone:
            phone_owner = await db.scalar(select(User).where(User.phone == normalized_phone))
            if phone_owner is not None and (customer is None or phone_owner.id != customer.id):
                raise HTTPException(status_code=409, detail="Telefone já pertence a outro cadastro")
        if customer is not None:
            # A pre-cadastro may have been created with only an e-mail. Once
            # the participant supplies the CPF, complete that record. Never
            # silently associate two different identities, however.
            stored_cpf = re.sub(r"\D", "", customer.cpf or "") or None
            if normalized_cpf and stored_cpf and stored_cpf != normalized_cpf:
                raise HTTPException(
                    status_code=409,
                    detail="O CPF informado não corresponde ao e-mail cadastrado",
                )
            if normalized_cpf and not stored_cpf:
                customer.cpf = normalized_cpf
            if normalized_phone and not customer.phone:
                customer.phone = normalized_phone
            if customer.must_change_password:
                _url, delivered = CustomerOnboardingService._activation_message(customer, source)
                await db.commit()
                return customer, False, "activation_link_email" if delivered else "activation_email_pending"
            await db.commit()
            return customer, False, None
        if not normalized_email:
            return None, False, None
        if await db.scalar(select(User.id).where(User.email == normalized_email)):
            raise HTTPException(status_code=409, detail="E-mail já pertence a outro cadastro")
        if normalized_phone and await db.scalar(select(User.id).where(User.phone == normalized_phone)):
            raise HTTPException(status_code=409, detail="Telefone já pertence a outro cadastro")
        clean_name = " ".join((name or "").split())
        if len(clean_name) < 3:
            raise HTTPException(status_code=422, detail="Informe o nome completo do cliente")
        customer = User(
            name=clean_name,
            firt_name=clean_name.split()[0],
            cpf=normalized_cpf,
            email=normalized_email,
            phone=normalized_phone,
            phone_is_whatsapp=phone_is_whatsapp,
            password_hash=hash_password(uuid4().hex),
            role=UserRoleEnum.CUSTOMER,
            must_change_password=True,
            temporary_password_expires_at=datetime.now(timezone.utc) + timedelta(hours=48),
        )
        db.add(customer)
        await db.flush()
        _activation_url, delivered = CustomerOnboardingService._activation_message(customer, source)
        return customer, True, "activation_link_email" if delivered else "activation_email_pending"
