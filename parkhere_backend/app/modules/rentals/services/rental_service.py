import asyncio
import json
import logging
import os
from pathlib import Path
from uuid import uuid4
from datetime import date, datetime, timedelta, timezone
from math import ceil
from zoneinfo import ZoneInfo
from urllib.parse import quote, urlencode
from urllib.request import Request, urlopen
from sqlalchemy import select, and_, or_
from sqlalchemy.orm import selectinload
from sqlalchemy.ext.asyncio import AsyncSession
from fastapi import HTTPException
from app.modules.users.models.user_model import User
from app.modules.users.models.user_model_role_enum import UserRoleEnum
from app.modules.users.customer_onboarding_service import CustomerOnboardingService
from ..models import (
    RentalCompany, RentalVehicle, RentalReservation, RentalCheckin,
    RentalCheckout, RentalPlan, RentalMaintenance, RentalItem, RentalContract, RentalFine, RentalVehicleGroup,
    RentalCustomerProfile,
)
from app.modules.parkings.models import Parking
from app.modules.partners.models import PartnerProfile
from app.modules.partners.operator_assignment_models import OperatorWorkShift
from app.modules.partners.operator_service_assignment_models import OperatorServiceAssignment
from app.modules.partners.affiliate_models import AffiliateServiceLink
from app.modules.platform_fees.service import PlatformFeeService
from app.modules.partners.financial_models import FinancialEntry

class RentalService:
    logger = logging.getLogger(__name__)
    DEFAULT_TERMS = (
        "MINUTA OPERACIONAL DE LOCAÇÃO DE VEÍCULO\n\n"
        "1. Partes e veículo. A reserva identifica locadora, locatário, veículo, período, "
        "valores, proteção e acessórios contratados.\n"
        "2. Entrega e devolução. A entrega depende da vistoria de retirada, aceite e "
        "comprovação das condições exigidas pela locadora. A devolução será registrada em "
        "vistoria final, ressalvado o desgaste normal de uso.\n"
        "3. Uso e responsabilidade. O locatário utilizará o veículo conforme a lei, a "
        "finalidade contratada e as condições apresentadas, comunicando ocorrências à locadora.\n"
        "4. Proteção, valores e cancelamento. Coberturas, franquias, valores, reembolso e "
        "cancelamento seguem o resumo da reserva e a política publicada pela locadora.\n"
        "5. Dados pessoais. CNH e registro fotográfico são usados para cadastro, segurança "
        "operacional e execução da locação. Esta minuta não usa reconhecimento facial automatizado.\n\n"
        "Esta é uma minuta operacional para o MVP e deve ser revisada pelo jurídico da locadora "
        "antes de uso externo."
    )

    @staticmethod
    def _contract_terms(company: RentalCompany | None) -> str:
        """Render the published rental rules inside the printable contract.

        The configuration is stored as JSON so each rental unit can edit its
        own rules.  Keeping this composition in the service guarantees that
        contracts created by staff and contracts opened later show the same
        protection, cancellation and delivery clauses.
        """
        if company is None:
            return RentalService.DEFAULT_TERMS
        settings = company.settings_json or {}
        if isinstance(settings, str):
            try:
                settings = json.loads(settings)
            except json.JSONDecodeError:
                settings = {}
        if not isinstance(settings, dict):
            settings = {}
        custom_text = settings.get("contract_text")
        sections: list[str] = [
            custom_text.strip()
            if isinstance(custom_text, str) and custom_text.strip()
            else RentalService.DEFAULT_TERMS
        ]
        labels = {
            "daily_validity_hours": "Diária válida por (horas)",
            "excess_hour_amount": "Hora excedente (R$)",
            "included_km_per_day": "Quilometragem incluída por diária",
            "included_km_per_month": "Quilometragem incluída por mês",
            "excess_km_amount": "Quilometragem excedente (R$)",
            "deposit_amount": "Caução (R$)",
            "reservation_fee_percent": "Taxa de reserva (%)",
            "refund_deadline_hours": "Prazo para reembolso (horas)",
            "after_deadline_policy": "Regra após o prazo",
            "requirements": "Requisitos para locação",
            "delivery_return_rules": "Entrega e devolução",
        }
        lines = []
        for key, label in labels.items():
            value = settings.get(key)
            if value not in (None, "", [], {}):
                if isinstance(value, list):
                    value = "; ".join(str(item) for item in value)
                lines.append(f"- {label}: {value}")
        protection = settings.get("protection_options") or settings.get("protections")
        if isinstance(protection, list) and protection:
            lines.append("- Proteções contratadas/configuradas:")
            for option in protection:
                if isinstance(option, dict):
                    name = option.get("name") or option.get("label") or "Proteção"
                    price = option.get("price_per_day") or option.get("price")
                    required = " (obrigatória)" if option.get("mandatory") else ""
                    suffix = f" — R$ {price}/dia" if price is not None else ""
                    lines.append(f"  • {name}{required}{suffix}")
        policy = settings.get("insurance_policy")
        if isinstance(policy, list) and policy:
            lines.append("- Cláusulas da proteção/seguro:")
            lines.extend(f"  • {clause}" for clause in policy if clause)
        if lines:
            sections.append("CONDIÇÕES PUBLICADAS PELA LOCADORA\n\n" + "\n".join(lines))
        return "\n\n".join(sections)

    @staticmethod
    def _assigned_company_ids(user: User):
        """Rental units an operator can access in the current context."""
        if not user.requires_shift:
            return select(OperatorServiceAssignment.service_unit_id).where(
                OperatorServiceAssignment.operator_id == user.id,
                OperatorServiceAssignment.service_type == "vehicle_rental",
                OperatorServiceAssignment.deleted_at.is_(None),
            )
        now = datetime.now(ZoneInfo("America/Sao_Paulo")).replace(tzinfo=None)
        return select(OperatorWorkShift.rental_company_id).where(
            OperatorWorkShift.operator_id == user.id,
            OperatorWorkShift.service_type == "vehicle_rental",
            OperatorWorkShift.rental_company_id.is_not(None),
            OperatorWorkShift.starts_at <= now,
            OperatorWorkShift.ends_at >= now,
        )

    @staticmethod
    async def _require_company_access(db: AsyncSession, company: RentalCompany, current_user: User) -> None:
        if current_user.role != UserRoleEnum.OPERATOR:
            return
        access_column = (
            OperatorServiceAssignment.service_unit_id
            if not current_user.requires_shift
            else OperatorWorkShift.rental_company_id
        )
        if not await db.scalar(
            RentalService._assigned_company_ids(current_user).where(
                access_column == company.id
            )
        ):
            raise HTTPException(status_code=403, detail="Operador sem acesso a esta locadora")

    @staticmethod
    async def list_groups(db: AsyncSession, company_id: str, current_user: User):
        company = await RentalService.company(db, company_id, current_user)
        result = await db.scalars(select(RentalVehicleGroup).where(
            RentalVehicleGroup.company_id == company.id,
            RentalVehicleGroup.is_active.is_(True),
        ).order_by(RentalVehicleGroup.is_default.desc(), RentalVehicleGroup.name))
        return result.all()

    @staticmethod
    async def set_group_blocked(db: AsyncSession, group_id: str, blocked: bool, current_user: User):
        if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN}:
            raise HTTPException(status_code=403, detail="Somente o gestor pode bloquear categorias")
        group = await db.scalar(select(RentalVehicleGroup).where(RentalVehicleGroup.id == group_id))
        if group is None:
            raise HTTPException(status_code=404, detail="Categoria não encontrada")
        company = await RentalService.company(db, group.company_id, current_user)
        await RentalService.ensure_approved_partner(db, current_user)
        group.is_blocked = blocked
        await db.commit()
        await db.refresh(group)
        return group

    @staticmethod
    async def create_group(db: AsyncSession, data, current_user: User):
        company = await RentalService.company(db, data.company_id, current_user)
        if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN} or company.tenant_id != current_user.tenant_id:
            raise HTTPException(status_code=403, detail='Sem permissão para cadastrar grupos de veículos')
        await RentalService.ensure_approved_partner(db, current_user)
        row = RentalVehicleGroup(**data.model_dump())
        db.add(row)
        await db.commit()
        await db.refresh(row)
        return row

    @staticmethod
    async def catalog_models(make: str, year: int, vehicle_type: str = 'car', model: str | None = None):
        """Consulta o catálogo público vPIC sem persistir dados externos automaticamente."""
        params = urlencode({'format': 'json'})
        path_type = 'car' if vehicle_type in {'car', 'suv', 'pickup', 'van', 'quadricycle', 'electric_car'} else 'motorcycle'
        url = f'https://vpic.nhtsa.dot.gov/api/vehicles/GetModelsForMakeYear/make/{quote(make)}/modelyear/{year}/vehicletype/{path_type}?{params}'

        def fetch():
            request = Request(url, headers={'User-Agent': 'ServiceHub/1.0'})
            with urlopen(request, timeout=8) as response:
                return json.loads(response.read().decode('utf-8'))

        try:
            payload = await asyncio.to_thread(fetch)
        except Exception as exc:
            raise HTTPException(status_code=502, detail=f'Catálogo de veículos indisponível: {exc}') from exc
        rows = payload.get('Results', [])
        if model:
            needle = model.casefold()
            rows = [row for row in rows if needle in str(row.get('Model_Name', '')).casefold()]
        image_urls = await RentalService._wikimedia_vehicle_images(make, model or (rows[0].get('Model_Name') if rows else ''), year)
        return [
            {
                'make': row.get('Make_Name'),
                'model': row.get('Model_Name'),
                'year': year,
                'vehicle_type': vehicle_type,
                'photo_urls': image_urls,
                'specifications': {'source': 'NHTSA vPIC'},
            }
            for row in rows[:50]
        ]

    @staticmethod
    async def _wikimedia_vehicle_images(make: str, model: str, year: int) -> list[str]:
        if not model:
            return []
        query = urlencode({
            'action': 'query', 'generator': 'search',
            'gsrsearch': f'{make} {model} car', 'gsrnamespace': '6',
            'gsrlimit': '4', 'prop': 'imageinfo',
            'iiprop': 'url|extmetadata', 'iiurlwidth': '640', 'format': 'json',
        })
        url = f'https://commons.wikimedia.org/w/api.php?{query}'

        def fetch():
            request = Request(url, headers={'User-Agent': 'ServiceHub/1.0 (vehicle catalog)'})
            with urlopen(request, timeout=8) as response:
                payload = json.loads(response.read().decode('utf-8'))
            pages = payload.get('query', {}).get('pages', {})
            return [
                info.get('thumburl') or info.get('url')
                for page in pages.values()
                for info in page.get('imageinfo', [])
                if info.get('thumburl') or info.get('url')
            ]

        try:
            return await asyncio.to_thread(fetch)
        except Exception:
            return []

    @staticmethod
    async def ensure_approved_partner(db: AsyncSession, current_user: User) -> None:
        if current_user.role == UserRoleEnum.SUPER_ADMIN:
            return
        # A partner may operate several service modules under the same tenant.
        # Rental approval is therefore valid when the tenant has an approved
        # profile and an active rental company, even if the original profile
        # was created as the parking matrix service.
        profile = await db.scalar(select(PartnerProfile).where(
            PartnerProfile.tenant_id == current_user.tenant_id,
            PartnerProfile.approval_status == 'approved',
        ).order_by(
            (PartnerProfile.service_type == 'vehicle_rental').desc(),
        ))
        company = await db.scalar(select(RentalCompany).where(
            RentalCompany.tenant_id == current_user.tenant_id,
            RentalCompany.is_active.is_(True),
        ))
        if profile is None or company is None:
            raise HTTPException(status_code=403, detail='A conta de locação ainda aguarda aprovação da plataforma')

    @staticmethod
    async def list_items(db: AsyncSession, company_id: str, current_user: User):
        company = await RentalService.company(db, company_id, current_user)
        stmt = select(RentalItem).where(RentalItem.company_id == company.id)
        if current_user.role == UserRoleEnum.CUSTOMER:
            stmt = stmt.where(RentalItem.is_active.is_(True))
        result = await db.scalars(stmt.order_by(RentalItem.name))
        return result.all()

    @staticmethod
    async def create_item(db: AsyncSession, data, current_user: User):
        company = await RentalService.company(db, data.company_id, current_user)
        if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN} or company.tenant_id != current_user.tenant_id:
            raise HTTPException(status_code=403, detail="Sem permissão para cadastrar itens")
        await RentalService.ensure_approved_partner(db, current_user)
        row = RentalItem(**data.model_dump())
        db.add(row)
        await db.commit(); await db.refresh(row); return row

    @staticmethod
    async def set_item_active(db: AsyncSession, item_id: str, active: bool, current_user: User):
        item = await db.scalar(select(RentalItem).where(RentalItem.id == item_id))
        if item is None:
            raise HTTPException(status_code=404, detail='Acessório não encontrado')
        company = await RentalService.company(db, item.company_id, current_user)
        if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN} or company.tenant_id != current_user.tenant_id:
            raise HTTPException(status_code=403, detail='Sem permissão para alterar acessórios')
        item.is_active = active
        await db.commit(); await db.refresh(item); return item

    @staticmethod
    async def get_contract(db: AsyncSession, reservation_id: str, current_user: User):
        reservation = await RentalService.get_reservation(db, reservation_id, current_user)
        contract = await db.scalar(select(RentalContract).where(RentalContract.reservation_id == reservation.id))
        if contract is None:
            company = await db.scalar(
                select(RentalCompany).where(RentalCompany.id == reservation.company_id)
            )
            contract = RentalContract(
                reservation_id=reservation.id,
                terms_text=RentalService._contract_terms(company),
                partner_terms_file_url=company.terms_file_url if company else None,
            )
            db.add(contract); await db.commit(); await db.refresh(contract)
        return contract

    @staticmethod
    async def accept_contract(db: AsyncSession, reservation_id: str, role: str, current_user: User):
        contract = await RentalService.get_contract(db, reservation_id, current_user)
        now = datetime.now(timezone.utc)
        if role == "customer":
            if current_user.role != UserRoleEnum.CUSTOMER:
                raise HTTPException(status_code=403, detail="Somente o cliente pode aceitar como cliente")
            contract.customer_accepted_at = now
        elif role == "customer_on_site":
            if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR, UserRoleEnum.SUPER_ADMIN}:
                raise HTTPException(status_code=403, detail="Sem permissão para registrar o aceite presencial")
            contract.customer_accepted_at = now
        else:
            raise HTTPException(status_code=422, detail="O aceite do contrato deve ser realizado pelo cliente")
        contract.status = "accepted" if contract.customer_accepted_at else "pending_customer"
        await db.commit(); await db.refresh(contract); return contract

    @staticmethod
    async def list_fines(db: AsyncSession, current_user: User):
        stmt = select(RentalFine).order_by(RentalFine.occurred_at.desc())
        if current_user.role == UserRoleEnum.CUSTOMER:
            stmt = stmt.join(RentalReservation).where(RentalReservation.user_id == current_user.id)
        elif current_user.role != UserRoleEnum.SUPER_ADMIN:
            stmt = stmt.join(RentalReservation).where(RentalReservation.tenant_id == current_user.tenant_id)
        return (await db.scalars(stmt)).all()

    @staticmethod
    async def create_fine(db: AsyncSession, data, current_user: User):
        if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR, UserRoleEnum.SUPER_ADMIN}:
            raise HTTPException(status_code=403, detail="Somente a equipe da locadora pode registrar multas")
        reservation = await RentalService.get_reservation(db, data.reservation_id, current_user)
        if reservation.vehicle_id != data.vehicle_id:
            raise HTTPException(status_code=422, detail="Veículo não pertence à reserva")
        row = RentalFine(**data.model_dump())
        db.add(row); await db.commit(); await db.refresh(row); return row

    @staticmethod
    async def list_plans(db: AsyncSession, company_id: str, current_user: User):
        company = await RentalService.company(db, company_id, current_user)
        result = await db.scalars(select(RentalPlan).where(
            RentalPlan.company_id == company.id,
            RentalPlan.is_active.is_(True),
        ).order_by(RentalPlan.name))
        return result.all()

    @staticmethod
    async def create_plan(db: AsyncSession, data, current_user: User):
        company = await RentalService.company(db, data.company_id, current_user)
        if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN} or company.tenant_id != current_user.tenant_id:
            raise HTTPException(status_code=403, detail="Sem permissão para cadastrar planos")
        await RentalService.ensure_approved_partner(db, current_user)
        if data.group_id:
            group = await db.scalar(select(RentalVehicleGroup).where(RentalVehicleGroup.id == data.group_id, RentalVehicleGroup.company_id == company.id, RentalVehicleGroup.is_active.is_(True)))
            if group is None:
                raise HTTPException(status_code=422, detail='Grupo de veículos inválido para esta locadora')
        plan = RentalPlan(**data.model_dump())
        db.add(plan); await db.commit(); await db.refresh(plan); return plan

    @staticmethod
    async def list_maintenance(db: AsyncSession, vehicle_id: str, current_user: User):
        vehicle = await db.scalar(select(RentalVehicle).join(RentalCompany).where(
            RentalVehicle.id == vehicle_id, RentalCompany.is_active.is_(True)
        ))
        if vehicle is None:
            raise HTTPException(status_code=404, detail="Veículo da locadora não encontrado")
        await RentalService.company(db, vehicle.company_id, current_user)
        result = await db.scalars(select(RentalMaintenance).where(
            RentalMaintenance.vehicle_id == vehicle_id
        ).order_by(RentalMaintenance.performed_at.desc()))
        return result.all()

    @staticmethod
    async def list_alerts(db: AsyncSession, current_user: User):
        """Return actionable fleet warnings without introducing a second alert model.

        Maintenance due dates and pending fines remain the source of truth. The
        endpoint is intentionally read-only and scoped to the current customer
        or partner tenant.
        """
        now = datetime.now(timezone.utc)
        alerts = []
        maintenance_stmt = select(RentalMaintenance, RentalVehicle).join(
            RentalVehicle, RentalVehicle.id == RentalMaintenance.vehicle_id
        ).join(RentalCompany, RentalCompany.id == RentalVehicle.company_id).where(
            RentalVehicle.is_active.is_(True),
            RentalMaintenance.next_due_at.is_not(None),
            RentalMaintenance.next_due_at <= now,
            RentalMaintenance.status != 'cancelled',
        )
        if current_user.role not in {UserRoleEnum.SUPER_ADMIN, UserRoleEnum.CUSTOMER}:
            maintenance_stmt = maintenance_stmt.where(RentalCompany.tenant_id == current_user.tenant_id)
        elif current_user.role == UserRoleEnum.CUSTOMER:
            maintenance_stmt = maintenance_stmt.where(False)
        for maintenance, vehicle in (await db.execute(maintenance_stmt)).all():
            alerts.append({'type': 'maintenance_due', 'severity': 'warning', 'vehicle_id': vehicle.id,
                           'message': f'Manutenção vencida: {maintenance.maintenance_type}',
                           'due_at': maintenance.next_due_at})

        # Mileage alerts are derived from the vehicle odometer and the latest
        # maintenance record.  The warning starts 1,000 km before the limit.
        mileage_stmt = select(RentalMaintenance, RentalVehicle).join(
            RentalVehicle, RentalVehicle.id == RentalMaintenance.vehicle_id
        ).join(RentalCompany, RentalCompany.id == RentalVehicle.company_id).where(
            RentalVehicle.is_active.is_(True),
            RentalMaintenance.next_due_odometer.is_not(None),
            RentalMaintenance.status != 'cancelled',
        )
        if current_user.role not in {UserRoleEnum.SUPER_ADMIN, UserRoleEnum.CUSTOMER}:
            mileage_stmt = mileage_stmt.where(RentalCompany.tenant_id == current_user.tenant_id)
        elif current_user.role == UserRoleEnum.CUSTOMER:
            mileage_stmt = mileage_stmt.where(False)
        for maintenance, vehicle in (await db.execute(mileage_stmt)).all():
            current = vehicle.current_odometer or 0
            due = maintenance.next_due_odometer
            if due is None or current < max(0, due - 1000):
                continue
            overdue = current >= due
            alerts.append({'type': 'maintenance_mileage',
                           'severity': 'critical' if overdue else 'warning',
                           'vehicle_id': vehicle.id,
                           'message': ('Manutenção vencida' if overdue else 'Manutenção próxima')
                                      + f': {maintenance.maintenance_type}',
                           'due_at': None})

        fine_stmt = select(RentalFine, RentalReservation).join(
            RentalReservation, RentalReservation.id == RentalFine.reservation_id
        ).where(RentalFine.status == 'pending')
        if current_user.role == UserRoleEnum.CUSTOMER:
            fine_stmt = fine_stmt.where(RentalReservation.user_id == current_user.id)
        elif current_user.role != UserRoleEnum.SUPER_ADMIN:
            fine_stmt = fine_stmt.where(RentalReservation.tenant_id == current_user.tenant_id)
        for fine, reservation in (await db.execute(fine_stmt)).all():
            alerts.append({'type': 'fine_pending', 'severity': 'critical', 'vehicle_id': fine.vehicle_id,
                           'reservation_id': reservation.id,
                           'message': f'Multa pendente de R$ {fine.amount:.2f}',
                           'due_at': fine.occurred_at})
        return alerts

    @staticmethod
    async def create_maintenance(db: AsyncSession, data, current_user: User):
        vehicle = await db.scalar(select(RentalVehicle).join(RentalCompany).where(
            RentalVehicle.id == data.vehicle_id, RentalCompany.is_active.is_(True)
        ))
        if vehicle is None:
            raise HTTPException(status_code=404, detail="Veículo da locadora não encontrado")
        company = await RentalService.company(db, vehicle.company_id, current_user)
        if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN} or company.tenant_id != current_user.tenant_id:
            raise HTTPException(status_code=403, detail="Sem permissão para registrar manutenção")
        await RentalService.ensure_approved_partner(db, current_user)
        payload = data.model_dump()
        # If the operator informs an interval, calculate the next odometer
        # automatically from the performed reading.  A manually supplied
        # value still wins, which allows manufacturer-specific schedules.
        if payload.get('next_due_odometer') is None and payload.get('interval_km') and payload.get('odometer') is not None:
            payload['next_due_odometer'] = payload['odometer'] + payload['interval_km']
        row = RentalMaintenance(**payload)
        if payload.get('odometer') is not None:
            vehicle.current_odometer = max(vehicle.current_odometer or 0, payload['odometer'])
            vehicle.last_service_odometer = payload['odometer']
        db.add(row)
        # A completed maintenance is an operational expense of the rental
        # service. Keep the detailed maintenance record as the source of truth
        # and mirror its monetary value in the shared financial ledger.
        if payload.get('cost') and payload['cost'] > 0:
            db.add(FinancialEntry(
                tenant_id=company.tenant_id,
                service_type='vehicle_rental',
                service_unit_id=company.id,
                created_by_id=current_user.id,
                created_by_name=current_user.name,
                entry_type='expense',
                category='maintenance',
                description=f"Manutenção {payload['maintenance_type']} · veículo {vehicle.plate or vehicle.id}",
                amount=round(float(payload['cost']), 2),
                payment_method='cash',
                entry_date=payload['performed_at'],
                status='completed',
                notes=payload.get('description') or payload.get('incident'),
            ))
        await db.commit(); await db.refresh(row); return row

    @staticmethod
    async def upload_maintenance_photo(db, maintenance_id, file, current_user: User):
        maintenance = await db.scalar(select(RentalMaintenance).where(RentalMaintenance.id == maintenance_id))
        if maintenance is None:
            raise HTTPException(status_code=404, detail='Revisão não encontrada')
        vehicle = await db.scalar(select(RentalVehicle).where(RentalVehicle.id == maintenance.vehicle_id, RentalVehicle.is_active.is_(True)))
        if vehicle is None:
            raise HTTPException(status_code=404, detail='Veículo da revisão não encontrado')
        company = await RentalService.company(db, vehicle.company_id, current_user)
        if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN} or company.tenant_id != current_user.tenant_id:
            raise HTTPException(status_code=403, detail='Sem permissão para adicionar fotos da revisão')
        suffix = Path(file.filename or '').suffix.lower()
        if suffix not in {'.jpg', '.jpeg', '.png', '.webp'}:
            raise HTTPException(status_code=415, detail='A imagem deve estar em JPG, PNG ou WEBP')
        content = await file.read()
        if len(content) > 30 * 1024 * 1024:
            raise HTTPException(status_code=413, detail='A imagem deve ter no máximo 30 MB')
        folder = Path(os.getenv('RENTAL_DOCUMENTS_DIR', '/app/storage/rental_documents'))
        folder.mkdir(parents=True, exist_ok=True)
        name = f'maintenance-{maintenance.id}-{uuid4().hex}{suffix}'
        (folder / name).write_bytes(content)
        urls = list(maintenance.photo_urls or [])
        url = f'/rentals/maintenance/{maintenance.id}/photos/{name}'
        urls.append(url)
        maintenance.photo_urls = urls[:8]
        await db.commit(); await db.refresh(maintenance)
        return {'photo_url': url, 'file_name': file.filename}

    @staticmethod
    async def read_maintenance_photo(db, maintenance_id, name, current_user: User):
        maintenance = await db.scalar(select(RentalMaintenance).where(RentalMaintenance.id == maintenance_id))
        if maintenance is None:
            raise HTTPException(status_code=404, detail='Revisão não encontrada')
        vehicle = await db.scalar(select(RentalVehicle).where(RentalVehicle.id == maintenance.vehicle_id, RentalVehicle.is_active.is_(True)))
        if vehicle is None:
            raise HTTPException(status_code=404, detail='Veículo da revisão não encontrado')
        company = await RentalService.company(db, vehicle.company_id, current_user)
        allowed_staff = current_user.role in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR, UserRoleEnum.SUPER_ADMIN} and company.tenant_id == current_user.tenant_id
        allowed_customer = current_user.role == UserRoleEnum.CUSTOMER and await db.scalar(select(RentalReservation.id).where(RentalReservation.vehicle_id == vehicle.id, RentalReservation.user_id == current_user.id)) is not None
        if not (allowed_staff or allowed_customer) or not any(str(item).endswith('/' + name) for item in (maintenance.photo_urls or [])):
            raise HTTPException(status_code=403, detail='Sem permissão para acessar esta foto')
        path = Path(os.getenv('RENTAL_DOCUMENTS_DIR', '/app/storage/rental_documents')) / name
        if not path.exists():
            raise HTTPException(status_code=404, detail='Foto da revisão não encontrada')
        return path

    @staticmethod
    async def list_companies(db: AsyncSession, current_user: User):
        stmt = select(RentalCompany).where(RentalCompany.is_active.is_(True))
        if current_user.role not in {UserRoleEnum.CUSTOMER, UserRoleEnum.SUPER_ADMIN}:
            stmt = stmt.where(RentalCompany.tenant_id == current_user.tenant_id)
        if current_user.role == UserRoleEnum.OPERATOR:
            stmt = stmt.where(
                RentalCompany.id.in_(RentalService._assigned_company_ids(current_user))
            )
        return (await db.scalars(stmt.order_by(RentalCompany.name))).all()

    @staticmethod
    async def search_customers(db: AsyncSession, query: str, current_user: User):
        """Return only the minimum data needed to identify a booking owner."""
        if current_user.role not in {
            UserRoleEnum.PARTNER_MANAGER,
            UserRoleEnum.OPERATOR,
            UserRoleEnum.SUPER_ADMIN,
        }:
            raise HTTPException(status_code=403, detail="Sem permissão para buscar clientes")
        needle = query.strip()
        if len(needle) < 3:
            raise HTTPException(status_code=422, detail="Informe ao menos três caracteres para buscar o cliente")
        pattern = f"%{needle}%"
        rows = await db.scalars(
            select(User).where(
                User.role == UserRoleEnum.CUSTOMER,
                User.is_active.is_(True),
                User.deleted_at.is_(None),
                or_(
                    User.name.ilike(pattern), User.email.ilike(pattern),
                    User.phone.ilike(pattern), User.cpf.ilike(pattern),
                ),
            ).order_by(User.name).limit(20)
        )
        return [
            {"id": row.id, "name": row.name, "email": row.email, "phone": row.phone, "cpf": row.cpf}
            for row in rows
        ]

    @staticmethod
    async def _customer_profile_payload(db, company, customer, *, account_created_now=False, onboarding_delivery=None):
        profile = await db.scalar(select(RentalCustomerProfile).where(
            RentalCustomerProfile.tenant_id == company.tenant_id,
            RentalCustomerProfile.user_id == customer.id,
            RentalCustomerProfile.deleted_at.is_(None),
        ))
        return {
            'user_id': customer.id,
            'name': customer.name,
            'cpf': customer.cpf,
            'email': customer.email,
            'phone': customer.phone,
            'phone_is_whatsapp': bool(customer.phone_is_whatsapp),
            'cnh_number': profile.cnh_number if profile else None,
            'cnh_valid_until': profile.cnh_valid_until if profile else None,
            'cnh_validation_status': (
                'missing' if not profile or not profile.cnh_document_path else
                'expired' if profile.cnh_valid_until and profile.cnh_valid_until < date.today() else
                'valid' if profile.cnh_valid_until else 'not_informed'
            ),
            'has_cnh_document': bool(profile and profile.cnh_document_path),
            'has_cnh_back_document': bool(profile and profile.cnh_back_document_path),
            'cnh_document_is_pdf': bool(
                profile
                and profile.cnh_document_path
                and Path(profile.cnh_document_path).suffix.lower() == '.pdf'
            ),
            'has_live_face_photo': bool(profile and profile.live_face_photo_path),
            'identity_capture_consent': bool(profile and profile.face_capture_consented_at),
            'identity_verified': bool(profile and profile.is_identity_verified),
            'account_created_now': account_created_now,
            'onboarding_delivery': onboarding_delivery,
        }

    @staticmethod
    async def register_customer(db, data, current_user):
        """Create or attach a real customer before a staff rental booking.

        This avoids a local-only reservation owner and binds the documentary
        evidence to the rental tenant instead of exposing it platform-wide.
        """
        if current_user.role not in {
            UserRoleEnum.PARTNER_MANAGER,
            UserRoleEnum.OPERATOR,
            UserRoleEnum.SUPER_ADMIN,
        }:
            raise HTTPException(status_code=403, detail='Sem permissão para cadastrar cliente')
        company = await RentalService.company(db, data.company_id, current_user)
        await RentalService._require_company_access(db, company, current_user)
        customer = await CustomerOnboardingService.find_by_cpf(db, data.cpf)
        created_now = False
        onboarding_delivery = None
        if customer is None:
            customer, created_now, onboarding_delivery = await CustomerOnboardingService.get_or_create(
                db,
                name=data.name,
                cpf=data.cpf,
                email=data.email,
                phone=data.phone,
                phone_is_whatsapp=data.phone_is_whatsapp,
                source='locação de veículos',
            )
            if customer is None:
                raise HTTPException(status_code=422, detail='E-mail é obrigatório para criar o acesso do cliente')

        profile = await db.scalar(select(RentalCustomerProfile).where(
            RentalCustomerProfile.tenant_id == company.tenant_id,
            RentalCustomerProfile.user_id == customer.id,
            RentalCustomerProfile.deleted_at.is_(None),
        ))
        if profile is None:
            profile = RentalCustomerProfile(
                tenant_id=company.tenant_id,
                user_id=customer.id,
                cnh_number=data.cnh_number,
                captured_by_id=current_user.id,
                face_capture_purpose=(
                    'Evidência visual de cadastro para a locação; não usada para reconhecimento facial automatizado.'
                    if data.face_capture_consent else None
                ),
                face_capture_consented_at=(datetime.now(timezone.utc) if data.face_capture_consent else None),
            )
            db.add(profile)
        else:
            if data.cnh_number:
                profile.cnh_number = data.cnh_number
            if data.face_capture_consent and profile.face_capture_consented_at is None:
                profile.face_capture_consented_at = datetime.now(timezone.utc)
                profile.face_capture_purpose = (
                    'Evidência visual de cadastro para a locação; não usada para reconhecimento facial automatizado.'
                )
        await db.commit()
        return await RentalService._customer_profile_payload(
            db, company, customer,
            account_created_now=created_now,
            onboarding_delivery=onboarding_delivery,
        )

    @staticmethod
    async def _customer_profile_for_company(db, company_id, customer_id, current_user):
        company = await RentalService.company(db, company_id, current_user)
        if current_user.role == UserRoleEnum.CUSTOMER:
            if current_user.id != customer_id:
                raise HTTPException(status_code=403, detail='Sem permissão para acessar este cadastro')
        else:
            await RentalService._require_company_access(db, company, current_user)
        profile = await db.scalar(select(RentalCustomerProfile).where(
            RentalCustomerProfile.tenant_id == company.tenant_id,
            RentalCustomerProfile.user_id == customer_id,
            RentalCustomerProfile.deleted_at.is_(None),
        ))
        if profile is None:
            raise HTTPException(status_code=404, detail='Cadastro de locação não encontrado')
        return company, profile

    @staticmethod
    async def get_customer_profile(db, company_id, customer_id, current_user):
        """Return the minimum rental verification state for an assisted booking.

        Documents remain behind their own authenticated file endpoints; this
        payload only tells the operator whether the required files exist.
        """
        company = await RentalService.company(db, company_id, current_user)
        if current_user.role == UserRoleEnum.CUSTOMER:
            if current_user.id != customer_id:
                raise HTTPException(status_code=403, detail='Sem permissão para acessar este cadastro')
        else:
            await RentalService._require_company_access(db, company, current_user)
        customer = await db.scalar(
            select(User).where(
                User.id == customer_id,
                User.deleted_at.is_(None),
            )
        )
        if customer is None:
            raise HTTPException(status_code=404, detail='Cliente não encontrado')
        return await RentalService._customer_profile_payload(db, company, customer)

    @staticmethod
    async def upload_customer_live_face(db, company_id, customer_id, file, current_user):
        if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR, UserRoleEnum.SUPER_ADMIN}:
            raise HTTPException(status_code=403, detail='Somente a equipe da locadora pode registrar a captura')
        _, profile = await RentalService._customer_profile_for_company(db, company_id, customer_id, current_user)
        if profile.face_capture_consented_at is None:
            raise HTTPException(status_code=422, detail='Registre o consentimento para a captura facial antes de fotografar')
        suffix = Path(file.filename or '').suffix.lower()
        if suffix not in {'.jpg', '.jpeg', '.png'}:
            raise HTTPException(status_code=415, detail='A captura deve ser uma foto JPG ou PNG feita no atendimento')
        content = await file.read()
        if len(content) > 8 * 1024 * 1024:
            raise HTTPException(status_code=413, detail='A foto deve ter no máximo 8 MB')
        folder = Path(os.getenv('RENTAL_DOCUMENTS_DIR', '/app/storage/rental_documents'))
        folder.mkdir(parents=True, exist_ok=True)
        name = f'{profile.id}-live-face-{uuid4().hex}{suffix}'
        (folder / name).write_bytes(content)
        profile.live_face_photo_path = name
        profile.captured_by_id = current_user.id
        # A face capture is the second stage of the vehicle release. When the
        # five vehicle inspection photos already exist, completing the face
        # capture atomically releases the reservation and the vehicle.
        reservation = await db.scalar(
            select(RentalReservation)
            .where(
                RentalReservation.company_id == company_id,
                RentalReservation.user_id == customer_id,
                RentalReservation.status == "confirmed",
            )
            .order_by(RentalReservation.created_at.desc())
        )
        if reservation is not None:
            contract = await db.scalar(select(RentalContract).where(
                RentalContract.reservation_id == reservation.id,
            ))
            if contract is not None:
                contract.customer_accepted_at = datetime.now(timezone.utc)
                contract.status = "accepted"
            checkin = await db.scalar(
                select(RentalCheckin).where(
                    RentalCheckin.reservation_id == reservation.id,
                )
            )
            if checkin is not None and len(checkin.photos or []) == 5:
                vehicle = await db.scalar(
                    select(RentalVehicle)
                    .where(RentalVehicle.id == reservation.vehicle_id)
                    .with_for_update()
                )
                if vehicle is not None and vehicle.status == "available":
                    vehicle.status = "rented"
                    reservation.status = "checked_in"
                    reservation.payment_hold_status = "released"
        await db.commit()
        return {'captured': True}

    @staticmethod
    async def upload_reservation_checkin_face(db, reservation_id, file, current_user):
        """Capture the driver's face from the customer app or staff device."""
        reservation = await RentalService.get_reservation(db, reservation_id, current_user)
        allowed_staff = current_user.role in {
            UserRoleEnum.PARTNER_MANAGER,
            UserRoleEnum.OPERATOR,
            UserRoleEnum.SUPER_ADMIN,
        }
        if not allowed_staff and reservation.user_id != current_user.id:
            raise HTTPException(status_code=403, detail="Sem permissão para esta captura")
        customer_profile = await db.scalar(
            select(RentalCustomerProfile).where(
                RentalCustomerProfile.user_id == reservation.user_id,
                RentalCustomerProfile.tenant_id == reservation.tenant_id,
                RentalCustomerProfile.deleted_at.is_(None),
            )
        )
        if customer_profile is None or customer_profile.face_capture_consented_at is None:
            raise HTTPException(status_code=422, detail="O consentimento da captura facial é obrigatório")
        checkin = await db.scalar(
            select(RentalCheckin).where(RentalCheckin.reservation_id == reservation.id)
        )
        if checkin is None or len(checkin.photos or []) != 5:
            raise HTTPException(status_code=409, detail='Conclua primeiro a vistoria com as cinco fotos do veículo')
        suffix = Path(file.filename or '').suffix.lower()
        if suffix not in {'.jpg', '.jpeg', '.png'}:
            raise HTTPException(status_code=415, detail='A captura deve ser uma foto JPG ou PNG')
        content = await file.read()
        if len(content) > 8 * 1024 * 1024:
            raise HTTPException(status_code=413, detail='A foto deve ter no máximo 8 MB')
        folder = Path(os.getenv('RENTAL_DOCUMENTS_DIR', '/app/storage/rental_documents'))
        folder.mkdir(parents=True, exist_ok=True)
        name = f'{customer_profile.id}-reservation-face-{uuid4().hex}{suffix}'
        (folder / name).write_bytes(content)
        customer_profile.live_face_photo_path = name
        customer_profile.captured_by_id = current_user.id
        contract = await db.scalar(select(RentalContract).where(
            RentalContract.reservation_id == reservation.id,
        ))
        if contract is not None:
            contract.customer_accepted_at = datetime.now(timezone.utc)
            contract.status = "accepted"
        vehicle = await db.scalar(
            select(RentalVehicle).where(RentalVehicle.id == reservation.vehicle_id).with_for_update()
        )
        if vehicle is None or vehicle.status != "available":
            raise HTTPException(status_code=409, detail='Veículo indisponível para liberação')
        vehicle.status = "rented"
        reservation.status = "checked_in"
        reservation.payment_hold_status = "released"
        await db.commit()
        return {'captured': True, 'status': 'checked_in'}

    @staticmethod
    async def upload_customer_cnh(db, company_id, customer_id, file, current_user, side='front', valid_until=None):
        allowed_staff = current_user.role in {
            UserRoleEnum.PARTNER_MANAGER,
            UserRoleEnum.OPERATOR,
            UserRoleEnum.SUPER_ADMIN,
        }
        if not allowed_staff and not (
            current_user.role == UserRoleEnum.CUSTOMER and current_user.id == customer_id
        ):
            raise HTTPException(status_code=403, detail='Somente o cliente da reserva ou a equipe da locadora pode anexar a CNH')
        company = await RentalService.company(db, company_id, current_user)
        if allowed_staff:
            await RentalService._require_company_access(db, company, current_user)
        profile = await db.scalar(select(RentalCustomerProfile).where(
            RentalCustomerProfile.tenant_id == company.tenant_id,
            RentalCustomerProfile.user_id == customer_id,
            RentalCustomerProfile.deleted_at.is_(None),
        ))
        if profile is None:
            profile = RentalCustomerProfile(
                tenant_id=company.tenant_id,
                user_id=customer_id,
            )
            db.add(profile)
            await db.flush()
        suffix = Path(file.filename or '').suffix.lower()
        if suffix not in {'.pdf', '.jpg', '.jpeg', '.png'}:
            raise HTTPException(status_code=415, detail='A CNH deve estar em PDF, JPG ou PNG')
        if side not in {'front', 'back'}:
            raise HTTPException(status_code=422, detail='Lado do documento inválido')
        if valid_until is not None and valid_until < date.today():
            raise HTTPException(
                status_code=422,
                detail='A CNH informada está vencida. Envie um documento válido para continuar.',
            )
        if side == 'back' and suffix == '.pdf':
            raise HTTPException(status_code=422, detail='O verso da CNH deve ser uma imagem JPG ou PNG')
        content = await file.read()
        if len(content) > 15 * 1024 * 1024:
            raise HTTPException(status_code=413, detail='O documento deve ter no máximo 15 MB')
        folder = Path(os.getenv('RENTAL_DOCUMENTS_DIR', '/app/storage/rental_documents'))
        folder.mkdir(parents=True, exist_ok=True)
        name = f'{profile.id}-cnh-{side}-{uuid4().hex}{suffix}'
        (folder / name).write_bytes(content)
        if side == 'back':
            profile.cnh_back_document_path = name
        else:
            profile.cnh_document_path = name
        if valid_until is not None:
            profile.cnh_valid_until = valid_until
        await db.commit()
        return {'uploaded': True}

    @staticmethod
    async def read_customer_verification_file(db, company_id, customer_id, kind, current_user):
        _, profile = await RentalService._customer_profile_for_company(
            db, company_id, customer_id, current_user
        )
        if kind == 'live-face':
            name = profile.live_face_photo_path
        elif kind == 'cnh-back':
            name = profile.cnh_back_document_path
        else:
            name = profile.cnh_document_path
        if not name:
            raise HTTPException(status_code=404, detail='Documento de verificação não encontrado')
        path = Path(os.getenv('RENTAL_DOCUMENTS_DIR', '/app/storage/rental_documents')) / name
        if not path.exists():
            raise HTTPException(status_code=404, detail='Arquivo de verificação não encontrado')
        return path

    @staticmethod
    async def list_vehicles(db: AsyncSession, company_id: str, current_user: User):
        company = await RentalService.company(db, company_id, current_user)
        stmt = select(RentalVehicle).where(
            RentalVehicle.company_id == company.id,
            RentalVehicle.is_active.is_(True),
        )
        if current_user.role == UserRoleEnum.CUSTOMER:
            stmt = stmt.where(RentalVehicle.status == "available")
        result = await db.scalars(stmt.order_by(RentalVehicle.created_at.desc()))
        return result.all()

    @staticmethod
    async def list_available_vehicles(
        db: AsyncSession,
        company_id: str,
        start_date: datetime,
        end_date: datetime,
        group_id: str | None,
        current_user: User,
        exclude_reservation_id: str | None = None,
    ):
        """Return fleet units free for the requested interval.

        Availability is calculated from reservations rather than only the
        current vehicle status, so future reservations are respected while
        completed/cancelled records do not block the inventory.
        """
        company = await RentalService.company(db, company_id, current_user)
        stmt = select(RentalVehicle).where(
            RentalVehicle.company_id == company.id,
            RentalVehicle.is_active.is_(True),
            RentalVehicle.status == "available",
        )
        if group_id:
            stmt = stmt.where(RentalVehicle.group_id == group_id)
        reserved = select(
            RentalReservation.vehicle_id,
            RentalReservation.start_date,
            RentalReservation.end_date,
        ).where(
            RentalReservation.company_id == company.id,
            RentalReservation.status.not_in(("cancelled", "completed")),
            # A pending/pre-reservation is only a request and must not make a
            # vehicle look guaranteed. The fleet is blocked only after the
            # reservation fee or the full amount is recorded.
            RentalReservation.approval_status == "approved",
            RentalReservation.payment_status.in_(("paid", "reservation_fee_paid")),
        )
        if exclude_reservation_id:
            reserved = reserved.where(RentalReservation.id != exclude_reservation_id)
        # A vehicle needs a three-hour turnaround window after each return.
        # Keep this calculation in the service instead of relying on a
        # database-specific DATE_ADD expression, so MySQL and test SQLite
        # behave identically.
        def _aware(value: datetime) -> datetime:
            """Normalize MySQL naive datetimes and API aware datetimes.

            Older rental rows were stored without timezone information while
            new requests arrive as UTC-aware values.  Comparing the two
            directly raises ``can't compare offset-naive and offset-aware``
            and made the availability screen fail.  Legacy values are stored
            in the application timezone and are converted to UTC here.
            """
            if value.tzinfo is None:
                return value.replace(tzinfo=ZoneInfo("America/Sao_Paulo")).astimezone(timezone.utc)
            return value.astimezone(timezone.utc)

        start_utc = _aware(start_date)
        end_utc = _aware(end_date)
        if end_utc <= start_utc:
            raise HTTPException(status_code=422, detail="O período da reserva é inválido")
        blocked_vehicle_ids = {
            vehicle_id
            for vehicle_id, existing_start, existing_end in (await db.execute(reserved)).all()
            if _aware(existing_start) < end_utc + timedelta(hours=3)
            and _aware(existing_end) + timedelta(hours=3) > start_utc
        }
        if blocked_vehicle_ids:
            stmt = stmt.where(~RentalVehicle.id.in_(blocked_vehicle_ids))
        return (await db.scalars(stmt.order_by(RentalVehicle.created_at.desc()))).all()

    @staticmethod
    async def company(db, company_id, current_user):
        company = await db.scalar(select(RentalCompany).where(RentalCompany.id == company_id, RentalCompany.is_active.is_(True)))
        # Older partner links exposed the tenant id instead of the rental-unit
        # id.  Keep those links working only when the tenant has one active
        # rental unit; once there are multiple units the caller must select the
        # concrete company id to avoid booking the wrong branch.
        tenant_unit_count = 0
        if company is None:
            tenant_units = (await db.scalars(select(RentalCompany).where(
                RentalCompany.tenant_id == company_id,
                RentalCompany.is_active.is_(True),
            ).order_by(RentalCompany.created_at))).all()
            tenant_unit_count = len(tenant_units)
            if len(tenant_units) == 1:
                company = tenant_units[0]
        if company is None:
            if tenant_unit_count > 1:
                RentalService.logger.warning(
                    "rental_unit_selection_required requested_id=%s user_id=%s tenant_id=%s active_units=%s",
                    company_id, current_user.id, current_user.tenant_id, tenant_unit_count,
                )
                raise HTTPException(status_code=422, detail={
                    "code": "RENTAL_UNIT_SELECTION_REQUIRED",
                    "message": "Selecione a unidade da locadora para continuar.",
                    "action": "Atualize a lista de locadoras e escolha uma unidade específica.",
                })
            RentalService.logger.warning(
                "rental_unit_not_found requested_id=%s user_id=%s tenant_id=%s",
                company_id, current_user.id, current_user.tenant_id,
            )
            raise HTTPException(status_code=404, detail={
                "code": "RENTAL_UNIT_NOT_FOUND",
                "message": "A locadora selecionada não foi encontrada ou está inativa.",
                "action": "Volte para a lista de serviços e selecione a locadora novamente.",
            })
        if current_user.role not in {UserRoleEnum.CUSTOMER, UserRoleEnum.SUPER_ADMIN} and company.tenant_id != current_user.tenant_id:
            RentalService.logger.warning(
                "rental_unit_forbidden company_id=%s user_id=%s user_tenant_id=%s company_tenant_id=%s",
                company.id, current_user.id, current_user.tenant_id, company.tenant_id,
            )
            raise HTTPException(status_code=403, detail={
                "code": "RENTAL_UNIT_FORBIDDEN",
                "message": "Você não tem acesso a esta unidade da locadora.",
                "action": "Entre com um usuário vinculado à unidade correta.",
            })
        await RentalService._require_company_access(db, company, current_user)
        return company

    @staticmethod
    async def create_company(db, data, current_user):
        if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN}:
            raise HTTPException(status_code=403, detail="Somente o gestor do parceiro pode criar uma locadora")
        if not current_user.tenant_id:
            raise HTTPException(status_code=403, detail="Conta sem parceiro associado")
        await RentalService.ensure_approved_partner(db, current_user)
        if data.parent_parking_id:
            parent = await db.scalar(select(Parking).where(
                Parking.id == data.parent_parking_id,
                Parking.tenant_id == current_user.tenant_id,
                Parking.is_active.is_(True),
            ))
            if parent is None:
                raise HTTPException(status_code=404, detail="Estacionamento matriz não encontrado")
        if data.parent_unit_id and not data.parent_service_type:
            raise HTTPException(status_code=422, detail="Informe o tipo do serviço matriz")
        payload = data.model_dump()
        # O primeiro serviço do tenant é a matriz; novas locadoras são filiais
        # mesmo quando o módulo é diferente do serviço principal.
        has_rental = bool(await db.scalar(select(RentalCompany.id).where(
            RentalCompany.tenant_id == current_user.tenant_id,
            RentalCompany.is_active.is_(True),
        )))
        payload['unit_kind'] = 'branch' if has_rental or data.parent_unit_id else 'matrix'
        payload['operating_hours'] = json.dumps(payload.get('operating_hours') or {})
        company = RentalCompany(tenant_id=current_user.tenant_id, **payload)
        db.add(company); await db.commit(); await db.refresh(company); return company

    @staticmethod
    async def update_company(db, company_id, data, current_user):
        company = await RentalService.company(db, company_id, current_user)
        if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN} or company.tenant_id != current_user.tenant_id:
            raise HTTPException(status_code=403, detail="Somente o gestor pode configurar a locadora")
        changes = data.model_dump(exclude_unset=True)
        if "operating_hours" in changes:
            company.operating_hours = json.dumps(changes["operating_hours"] or {})
        if "settings" in changes:
            company.settings_json = json.dumps(changes["settings"] or {})
        if "contract_text" in changes:
            settings = company.settings or {}
            text = changes["contract_text"]
            if text is None or not str(text).strip():
                settings.pop("contract_text", None)
            else:
                settings["contract_text"] = str(text).strip()
            company.settings_json = json.dumps(settings, ensure_ascii=False)
        await db.commit(); await db.refresh(company)
        return company

    @staticmethod
    async def upload_company_logo(db, company_id, file, current_user):
        company = await RentalService.company(db, company_id, current_user)
        if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN} or company.tenant_id != current_user.tenant_id:
            raise HTTPException(status_code=403, detail='Sem permissão para alterar a logo do serviço')
        suffix = Path(file.filename or '').suffix.lower()
        if suffix not in {'.jpg', '.jpeg', '.png', '.webp'}:
            raise HTTPException(status_code=415, detail='A logo deve estar em JPG, PNG ou WEBP')
        content = await file.read()
        if len(content) > 10 * 1024 * 1024:
            raise HTTPException(status_code=413, detail='A logo deve ter no máximo 10 MB')
        folder = Path(os.getenv('RENTAL_DOCUMENTS_DIR', '/app/storage/rental_documents'))
        folder.mkdir(parents=True, exist_ok=True)
        name = f'{company.id}-logo-{uuid4().hex}{suffix}'
        (folder / name).write_bytes(content)
        company.logo_file_url = f'/rentals/companies/{company.id}/logo/{name}'
        await db.commit(); await db.refresh(company)
        return {'logo_url': company.logo_file_url}

    @staticmethod
    async def read_company_logo(db, company_id, name, current_user):
        company = await RentalService.company(db, company_id, current_user)
        if not company.logo_file_url or not company.logo_file_url.endswith('/' + name):
            raise HTTPException(status_code=404, detail='Logo não encontrada')
        if current_user.role not in {UserRoleEnum.CUSTOMER, UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR, UserRoleEnum.SUPER_ADMIN}:
            raise HTTPException(status_code=403, detail='Sem permissão para acessar a logo')
        path = Path(os.getenv('RENTAL_DOCUMENTS_DIR', '/app/storage/rental_documents')) / name
        if not path.exists():
            raise HTTPException(status_code=404, detail='Arquivo da logo não encontrado')
        return path

    @staticmethod
    async def upload_company_terms(db, company_id, file, current_user):
        company = await RentalService.company(db, company_id, current_user)
        if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN} or company.tenant_id != current_user.tenant_id:
            raise HTTPException(status_code=403, detail="Sem permissão para alterar os termos")
        suffix = Path(file.filename or "").suffix.lower()
        if suffix != ".pdf":
            raise HTTPException(status_code=415, detail="Os termos devem ser enviados em PDF")
        content = await file.read()
        if len(content) > 15 * 1024 * 1024:
            raise HTTPException(status_code=413, detail="O arquivo deve ter no máximo 15 MB")
        folder = Path(os.getenv("RENTAL_DOCUMENTS_DIR", "/app/storage/rental_documents"))
        folder.mkdir(parents=True, exist_ok=True)
        name = f"{company.id}-terms-{uuid4().hex}.pdf"
        (folder / name).write_bytes(content)
        company.terms_file_url = f"/rentals/companies/{company.id}/terms/{name}"
        await db.commit(); await db.refresh(company)
        return {"terms_file_url": company.terms_file_url}

    @staticmethod
    async def read_company_terms(db, company_id, name, current_user):
        company = await RentalService.company(db, company_id, current_user)
        if not company.terms_file_url or not company.terms_file_url.endswith("/" + name):
            raise HTTPException(status_code=404, detail="Termos não encontrados")
        path = Path(os.getenv("RENTAL_DOCUMENTS_DIR", "/app/storage/rental_documents")) / name
        if not path.exists():
            raise HTTPException(status_code=404, detail="Arquivo de termos não encontrado")
        return path

    @staticmethod
    async def create_vehicle(db, data, current_user):
        company = await RentalService.company(db, data.company_id, current_user)
        if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN} or company.tenant_id != current_user.tenant_id:
            raise HTTPException(status_code=403, detail="Sem permissão para cadastrar veículos")
        await RentalService.ensure_approved_partner(db, current_user)
        if data.group_id:
            group = await db.scalar(select(RentalVehicleGroup).where(RentalVehicleGroup.id == data.group_id, RentalVehicleGroup.company_id == company.id, RentalVehicleGroup.is_active.is_(True)))
            if group is None:
                raise HTTPException(status_code=422, detail='Grupo de veículos inválido para esta locadora')
        payload = data.model_dump()
        if payload.get('manufacture_year') is None:
            payload['manufacture_year'] = payload.get('year')
        vehicle = RentalVehicle(**payload); db.add(vehicle); await db.commit(); await db.refresh(vehicle); return vehicle

    @staticmethod
    async def update_vehicle(db, vehicle_id, data, current_user):
        vehicle = await db.scalar(select(RentalVehicle).where(RentalVehicle.id == vehicle_id, RentalVehicle.is_active.is_(True)))
        if vehicle is None:
            raise HTTPException(status_code=404, detail='Veículo não encontrado')
        company = await RentalService.company(db, vehicle.company_id, current_user)
        if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN} or company.tenant_id != current_user.tenant_id:
            raise HTTPException(status_code=403, detail='Sem permissão para editar veículos')
        await RentalService.ensure_approved_partner(db, current_user)
        payload = data.model_dump(exclude_unset=True)
        if payload.get('group_id') is not None:
            group = await db.scalar(select(RentalVehicleGroup).where(
                RentalVehicleGroup.id == payload['group_id'], RentalVehicleGroup.company_id == company.id,
                RentalVehicleGroup.is_active.is_(True)))
            if group is None:
                raise HTTPException(status_code=422, detail='Grupo de veículos inválido para esta locadora')
        for key, value in payload.items():
            setattr(vehicle, key, value)
        if vehicle.manufacture_year is None:
            vehicle.manufacture_year = vehicle.year
        await db.commit(); await db.refresh(vehicle); return vehicle

    @staticmethod
    async def upload_crlv(db, vehicle_id, file, current_user):
        vehicle = await db.scalar(select(RentalVehicle).where(RentalVehicle.id == vehicle_id, RentalVehicle.is_active.is_(True)))
        if vehicle is None:
            raise HTTPException(status_code=404, detail='Veículo não encontrado')
        company = await RentalService.company(db, vehicle.company_id, current_user)
        allowed_staff = current_user.role in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR, UserRoleEnum.SUPER_ADMIN} and company.tenant_id == current_user.tenant_id
        allowed_customer = False
        if current_user.role == UserRoleEnum.CUSTOMER:
            allowed_customer = await db.scalar(select(RentalReservation.id).where(
                RentalReservation.vehicle_id == vehicle.id, RentalReservation.user_id == current_user.id
            )) is not None
        if not (allowed_staff or allowed_customer):
            raise HTTPException(status_code=403, detail='Sem permissão para acessar o documento do veículo')
        suffix = Path(file.filename or '').suffix.lower()
        allowed = {'.pdf': 'application/pdf', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.png': 'image/png'}
        if suffix not in allowed or (file.content_type and file.content_type != allowed[suffix]):
            raise HTTPException(status_code=415, detail='O CRLV deve estar em PDF, JPG ou PNG')
        content = await file.read()
        if len(content) > 30 * 1024 * 1024:
            raise HTTPException(status_code=413, detail='O arquivo do CRLV deve ter no máximo 30 MB')
        folder = Path(os.getenv('RENTAL_DOCUMENTS_DIR', '/app/storage/rental_documents'))
        folder.mkdir(parents=True, exist_ok=True)
        name = f'{vehicle.id}-{uuid4().hex}{suffix}'
        path = folder / name
        path.write_bytes(content)
        vehicle.crlv_file_url = f'/rentals/vehicles/{vehicle.id}/documents/crlv'
        await db.commit(); await db.refresh(vehicle)
        return {'file_url': vehicle.crlv_file_url, 'file_name': file.filename}

    @staticmethod
    async def read_crlv(db, vehicle_id, current_user):
        vehicle = await db.scalar(select(RentalVehicle).where(RentalVehicle.id == vehicle_id, RentalVehicle.is_active.is_(True)))
        if vehicle is None or not vehicle.crlv_file_url:
            raise HTTPException(status_code=404, detail='CRLV não encontrado')
        company = await RentalService.company(db, vehicle.company_id, current_user)
        allowed_staff = current_user.role in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR, UserRoleEnum.SUPER_ADMIN} and company.tenant_id == current_user.tenant_id
        allowed_customer = current_user.role == UserRoleEnum.CUSTOMER and await db.scalar(select(RentalReservation.id).where(RentalReservation.vehicle_id == vehicle.id, RentalReservation.user_id == current_user.id)) is not None
        if not (allowed_staff or allowed_customer):
            raise HTTPException(status_code=403, detail='Sem permissão para acessar o documento do veículo')
        folder = Path(os.getenv('RENTAL_DOCUMENTS_DIR', '/app/storage/rental_documents'))
        files = list(folder.glob(f'{vehicle.id}-*'))
        if not files:
            raise HTTPException(status_code=404, detail='Arquivo do CRLV não encontrado')
        return files[0]

    @staticmethod
    async def upload_vehicle_photo(db, vehicle_id, file, current_user):
        vehicle = await db.scalar(select(RentalVehicle).where(RentalVehicle.id == vehicle_id, RentalVehicle.is_active.is_(True)))
        if vehicle is None:
            raise HTTPException(status_code=404, detail='Veículo não encontrado')
        company = await RentalService.company(db, vehicle.company_id, current_user)
        if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN} or company.tenant_id != current_user.tenant_id:
            raise HTTPException(status_code=403, detail='Sem permissão para adicionar fotos')
        suffix = Path(file.filename or '').suffix.lower()
        if suffix not in {'.jpg', '.jpeg', '.png', '.webp'}:
            raise HTTPException(status_code=415, detail='A foto deve estar em JPG, PNG ou WEBP')
        content = await file.read()
        if len(content) > 30 * 1024 * 1024:
            raise HTTPException(status_code=413, detail='A foto deve ter no máximo 30 MB')
        folder = Path(os.getenv('RENTAL_DOCUMENTS_DIR', '/app/storage/rental_documents'))
        folder.mkdir(parents=True, exist_ok=True)
        name = f'{vehicle.id}-photo-{uuid4().hex}{suffix}'
        (folder / name).write_bytes(content)
        urls = list(vehicle.photo_urls or [])
        urls.append(f'/rentals/vehicles/{vehicle.id}/photos/{name}')
        vehicle.photo_urls = urls[:8]
        await db.commit(); await db.refresh(vehicle)
        return {'photo_url': urls[-1]}

    @staticmethod
    async def read_vehicle_photo(db, vehicle_id, name, current_user):
        vehicle = await db.scalar(select(RentalVehicle).where(RentalVehicle.id == vehicle_id, RentalVehicle.is_active.is_(True)))
        if vehicle is None:
            raise HTTPException(status_code=404, detail='Veículo não encontrado')
        company = await RentalService.company(db, vehicle.company_id, current_user)
        allowed_staff = current_user.role in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR, UserRoleEnum.SUPER_ADMIN} and company.tenant_id == current_user.tenant_id
        allowed_customer = current_user.role == UserRoleEnum.CUSTOMER and await db.scalar(select(RentalReservation.id).where(RentalReservation.vehicle_id == vehicle.id, RentalReservation.user_id == current_user.id)) is not None
        if not (allowed_staff or allowed_customer) or not any(str(item).endswith('/' + name) for item in (vehicle.photo_urls or [])):
            raise HTTPException(status_code=403, detail='Sem permissão para acessar esta foto')
        path = Path(os.getenv('RENTAL_DOCUMENTS_DIR', '/app/storage/rental_documents')) / name
        if not path.exists(): raise HTTPException(status_code=404, detail='Foto não encontrada')
        return path

    @staticmethod
    async def create_reservation(db, data, current_user):
        is_customer = current_user.role == UserRoleEnum.CUSTOMER
        is_partner_staff = current_user.role in {
            UserRoleEnum.PARTNER_MANAGER,
            UserRoleEnum.OPERATOR,
            UserRoleEnum.SUPER_ADMIN,
        }
        if not (is_customer or is_partner_staff):
            raise HTTPException(status_code=403, detail="Sem permissão para criar reservas de veículos")
        # A customer must explicitly accept terms in self-service.  In the
        # assisted flow the signature is captured at pickup, after payment
        # and before vehicle release.
        if is_customer and not data.terms_accepted:
            raise HTTPException(status_code=422, detail="Aceite os termos da locação para continuar")
        company = await RentalService.company(db, data.company_id, current_user)
        customer = current_user
        if is_partner_staff:
            if not data.customer_user_id:
                raise HTTPException(status_code=422, detail="Selecione o cliente para criar a reserva")
            customer = await db.scalar(select(User).where(
                User.id == data.customer_user_id,
                User.role == UserRoleEnum.CUSTOMER,
                User.is_active.is_(True),
                User.deleted_at.is_(None),
            ))
            if customer is None:
                raise HTTPException(status_code=404, detail="Cliente não encontrado ou inativo")
            # A documentação é validada na etapa de CNH/check-in, não no
            # início da reserva. Se o cliente já possui uma CNH cadastrada,
            # o perfil é reutilizado; caso contrário, a reserva pode ser
            # criada e a pendência fica visível para conclusão antes da
            # retirada do veículo.
        vehicle = await db.scalar(select(RentalVehicle).where(
            RentalVehicle.id == data.vehicle_id, RentalVehicle.company_id == company.id,
            RentalVehicle.status == "available", RentalVehicle.is_active.is_(True)).with_for_update())
        if vehicle is None: raise HTTPException(status_code=409, detail="Veículo indisponível")
        # Serialize booking decisions per physical vehicle. A concurrent
        # create waits for this lock and then sees the newly persisted agenda.
        available_vehicles = await RentalService.list_available_vehicles(
            db, company.id, data.start_date, data.end_date, None, current_user,
        )
        if data.vehicle_id not in {row.id for row in available_vehicles}:
            raise HTTPException(
                status_code=409,
                detail="O veículo não está disponível para o período selecionado",
            )
        if vehicle.group_id and await db.scalar(select(RentalVehicleGroup.id).where(
            RentalVehicleGroup.id == vehicle.group_id,
            RentalVehicleGroup.is_blocked.is_(True),
        )):
            raise HTTPException(status_code=409, detail="A categoria deste veículo está bloqueada")
        plan = None
        if data.plan_id:
            plan = await db.scalar(select(RentalPlan).where(
                RentalPlan.id == data.plan_id,
                RentalPlan.company_id == company.id,
                RentalPlan.is_active.is_(True),
            ))
            if plan is None:
                raise HTTPException(status_code=404, detail="Plano de locação não encontrado")
            if plan.group_id and await db.scalar(select(RentalVehicleGroup.id).where(
                RentalVehicleGroup.id == plan.group_id,
                RentalVehicleGroup.is_blocked.is_(True),
            )):
                raise HTTPException(status_code=409, detail="A categoria deste veículo está bloqueada")
        # A vehicle has its own daily rate. Legacy plans remain readable for
        # old reservations only; they must never silently override the price
        # shown for the selected vehicle.
        days = max(1, ceil((data.end_date - data.start_date).total_seconds() / 86400))
        daily_price = vehicle.price_per_day
        protection_options = (company.settings or {}).get("protection_options", [])
        if not protection_options and plan:
            protection_options = plan.protection_options or []
        if not protection_options:
            protection_options = [{"code": "basic", "name": "Proteção básica", "description": "Cobertura obrigatória", "price_per_day": 0, "mandatory": True}]
        selected = next((item for item in protection_options if item.get("code") == data.protection_code), None)
        if selected is None:
            raise HTTPException(status_code=422, detail="Proteção selecionada não está disponível para este veículo")
        basic = next((item for item in protection_options if item.get("code") == "basic"), None)
        if basic and basic.get("mandatory") and data.protection_code == "":
            raise HTTPException(status_code=422, detail="A proteção básica é obrigatória")
        protection_price = float(selected.get("price_per_day") or 0)
        extras_payload = data.extras or {}
        booking_kind = extras_payload.get("booking_kind", "reservation")
        if booking_kind not in {"reservation", "pre_reservation"}:
            raise HTTPException(status_code=422, detail="Tipo de registro de reserva inválido")
        item_ids = extras_payload.get('item_ids', []) if isinstance(extras_payload, dict) else []
        selected_items = []
        if item_ids:
            selected_items = list(await db.scalars(select(RentalItem).where(
                RentalItem.company_id == company.id,
                RentalItem.id.in_([str(item_id) for item_id in item_ids]),
                RentalItem.is_active.is_(True),
            )))
            if len(selected_items) != len(set(str(item_id) for item_id in item_ids)):
                raise HTTPException(status_code=422, detail='Um ou mais acessórios não estão disponíveis')
        accessories_price = round(sum(float(item.price_per_day or 0) for item in selected_items), 2)
        base_amount = round((daily_price + protection_price + accessories_price) * days, 2)
        if selected_items:
            extras_payload = {
                **extras_payload,
                'items_snapshot': [
                    {'id': item.id, 'name': item.name, 'price_per_day': float(item.price_per_day or 0)}
                    for item in selected_items
                ],
                'accessories_amount': round(accessories_price * days, 2),
            }
        fee_lines = await PlatformFeeService.calculate_lines(
            db,
            {
                "vehicle_rental_customer": base_amount,
                "vehicle_rental_partner": base_amount,
            },
            company.tenant_id,
        )
        customer_fee = round(sum(
            line.fee_amount for line in fee_lines
            if line.service_type == "vehicle_rental_customer"
        ), 2)
        establishment_fee = round(sum(
            line.fee_amount for line in fee_lines
            if line.service_type == "vehicle_rental_partner"
        ), 2)
        platform_fee = round(customer_fee + establishment_fee, 2)
        final_total = round(base_amount + customer_fee, 2)
        # Commercial booking rules belong to the rental company, not to a
        # legacy rental plan. A plan may still be attached to old reservations,
        # so it is only a backwards-compatible fallback when this company has
        # not completed the new configuration yet.
        company_settings = company.settings or {}
        reservation_fee_mode = company_settings.get("reservation_fee_mode")
        reservation_fee_value = company_settings.get("reservation_fee_value")
        if reservation_fee_mode not in {"percentage", "fixed"}:
            reservation_fee_mode = (
                (plan.reservation_fee_mode or "percentage")
                if plan
                else "percentage"
            )
        try:
            reservation_fee_value = float(reservation_fee_value)
        except (TypeError, ValueError):
            reservation_fee_value = (
                float(plan.reservation_fee_value or 0) if plan else 0
            )
        if reservation_fee_value < 0:
            raise HTTPException(
                status_code=422,
                detail="A taxa de reserva configurada não pode ser negativa",
            )
        if reservation_fee_mode == "fixed":
            reservation_fee_amount = round(min(final_total, reservation_fee_value), 2)
        else:
            reservation_fee_percent = reservation_fee_value or (
                float(plan.reservation_fee_percent or 0) if plan else 0
            )
            if reservation_fee_percent > 100:
                raise HTTPException(
                    status_code=422,
                    detail="A taxa percentual de reserva deve ser de no máximo 100%",
                )
            reservation_fee_amount = round(final_total * reservation_fee_percent / 100, 2)
        balance_due_amount = round(final_total - reservation_fee_amount, 2)
        # Snapshot the two commercial commissions.  The same generic
        # affiliate contract is used by every service module; rental merely
        # resolves it against this locadora unit.  No commission is paid until
        # a reservation is actually paid.
        affiliate_amount = 0.0
        if data.affiliate_code:
            # Referral URLs carry the affiliate profile code (for example
            # ``LP-1234``), while old links carried their own public slug.
            # Accept both representations without trusting an arbitrary code.
            link = await db.scalar(select(AffiliateServiceLink).join(
                User, User.id == AffiliateServiceLink.affiliate_user_id
            ).join(
                PartnerProfile, PartnerProfile.tenant_id == User.tenant_id
            ).where(
                AffiliateServiceLink.partner_tenant_id == company.tenant_id,
                AffiliateServiceLink.service_type == "vehicle_rental",
                AffiliateServiceLink.service_unit_id == company.id,
                AffiliateServiceLink.status == "approved",
                AffiliateServiceLink.deleted_at.is_(None),
                ((AffiliateServiceLink.public_slug == data.affiliate_code) |
                 (PartnerProfile.affiliate_code == data.affiliate_code)),
            ))
            if link is not None:
                try:
                    commission_value = float(link.commission_value or 0)
                except (TypeError, ValueError):
                    commission_value = 0.0
                affiliate_amount = commission_value if link.commission_type == "fixed" else base_amount * commission_value / 100
        operator_amount = 0.0
        if is_partner_staff:
            assignment = await db.scalar(select(OperatorServiceAssignment).where(
                OperatorServiceAssignment.operator_id == current_user.id,
                OperatorServiceAssignment.service_type == "vehicle_rental",
                OperatorServiceAssignment.service_unit_id == company.id,
                OperatorServiceAssignment.deleted_at.is_(None),
            ))
            settings = company.settings or {}
            commission_type = assignment.commission_type if assignment and assignment.commission_type else settings.get("operator_commission_type", "percentage")
            commission_value = assignment.commission_value if assignment and assignment.commission_value is not None else settings.get("operator_commission_value", 0)
            try:
                commission_value = float(commission_value or 0)
            except (TypeError, ValueError):
                commission_value = 0.0
            operator_amount = commission_value if commission_type == "fixed" else base_amount * commission_value / 100
        reservation = RentalReservation(tenant_id=company.tenant_id, user_id=customer.id,
            company_id=company.id, vehicle_id=vehicle.id, plan_id=plan.id if plan else data.plan_id,
            start_date=data.start_date, end_date=data.end_date,
            total_price=final_total, base_amount=base_amount,
            customer_fee_amount=customer_fee,
            establishment_fee_amount=establishment_fee,
            platform_fee_amount=platform_fee, final_total=final_total,
            platform_fee_snapshot=json.dumps([line.to_dict() for line in fee_lines]),
            status="pending",
            # Vehicle reservations do not have a second partner-approval
            # stage. Availability plus payment determine confirmation; the
            # customer contract acceptance is collected separately.
            approval_status="approved",
            approval_mode_snapshot="automatic",
            payment_status="pending", extras=json.dumps(extras_payload), km_start=data.km_start,
            protection_code=data.protection_code, protection_price_per_day=protection_price,
            payment_mode=data.payment_mode, reservation_fee_amount=reservation_fee_amount,
            balance_due_amount=balance_due_amount, payment_hold_status="pending",
            reservation_fee_status="pending")
        reservation.affiliate_code = data.affiliate_code
        reservation.affiliate_commission_amount = round(affiliate_amount, 2)
        reservation.operator_commission_amount = round(operator_amount, 2)
        contract = RentalContract(
            reservation=reservation,
            terms_text=RentalService._contract_terms(company),
            partner_terms_file_url=company.terms_file_url,
            # A team member cannot manufacture consent on behalf of a client.
            # It is collected from the customer session or at pickup.
            # The final contract signature is collected after payment and
            # before pickup; the initial booking terms are not that signature.
            customer_accepted_at=None,
            status="pending_customer",
        )
        db.add(contract)
        db.add(reservation)
        await db.commit()
        # Relationship-backed response fields (vehicle_name/company_name)
        # cannot lazy-load during FastAPI/Pydantic serialization in an async
        # session. Reload explicitly with the response graph.
        return await RentalService._reservation_with_relations(db, reservation.id)

    @staticmethod
    async def _reservation_with_relations(db, reservation_id: str):
        reservation = await db.scalar(
            select(RentalReservation)
            .options(
                selectinload(RentalReservation.vehicle),
                selectinload(RentalReservation.company),
                selectinload(RentalReservation.plan),
                selectinload(RentalReservation.user),
            )
            .where(RentalReservation.id == reservation_id)
        )
        if reservation is None:
            raise HTTPException(status_code=404, detail="Reserva de locação não encontrada")
        return reservation

    @staticmethod
    async def get_reservation(db, reservation_id, current_user):
        reservation = await RentalService._reservation_with_relations(db, reservation_id)
        if reservation is None or (current_user.role == UserRoleEnum.CUSTOMER and reservation.user_id != current_user.id) or (current_user.role != UserRoleEnum.CUSTOMER and reservation.tenant_id != current_user.tenant_id):
            raise HTTPException(status_code=404, detail="Reserva de locação não encontrada")
        if current_user.role == UserRoleEnum.OPERATOR:
            await RentalService._require_company_access(db, reservation.company, current_user)
        return reservation

    @staticmethod
    async def list_reservations(db, current_user):
        stmt = (select(RentalReservation)
                .options(
                    selectinload(RentalReservation.vehicle),
                    selectinload(RentalReservation.company),
                    selectinload(RentalReservation.user),
                )
                .order_by(RentalReservation.created_at.desc()))
        if current_user.role == UserRoleEnum.CUSTOMER:
            stmt = stmt.where(RentalReservation.user_id == current_user.id)
        elif current_user.role != UserRoleEnum.SUPER_ADMIN:
            stmt = stmt.where(RentalReservation.tenant_id == current_user.tenant_id)
        if current_user.role == UserRoleEnum.OPERATOR:
            stmt = stmt.where(
                RentalReservation.company_id.in_(RentalService._assigned_company_ids(current_user))
            )
        return (await db.scalars(stmt)).all()

    @staticmethod
    async def pay_reservation(db, reservation_id, method, current_user, payment_mode=None):
        """Record the selected payment form until the payment provider is live.

        This endpoint keeps its legacy name for the mobile contract, but must
        not simulate money receipt, booking confirmation or partner payout.
        """
        reservation = await RentalService.get_reservation(db, reservation_id, current_user)
        if reservation.status in {"cancelled", "completed", "checked_in"}:
            raise HTTPException(status_code=409, detail="Reserva não aceita pagamento neste status")
        if reservation.payment_status == "paid":
            return reservation
        # Payment precedes the final contract signature. The customer accepts
        # the printable/app contract after payment and before pickup.
        mode = payment_mode or reservation.payment_mode or "full"
        if mode == "reservation_fee" and reservation.reservation_fee_amount <= 0:
            raise HTTPException(status_code=422, detail="Esta locadora não configurou taxa de reserva")
        reservation.payment_mode = mode
        reservation.payment_status = "method_registered"
        reservation.payment_method = method
        reservation.payment_hold_status = "not_started"
        reservation.reservation_fee_status = (
            "method_registered" if mode == "reservation_fee" else "not_applicable"
        )
        await db.commit()
        return await RentalService._reservation_with_relations(db, reservation.id)

    @staticmethod
    async def confirm_manual_payment(db, reservation_id, data, current_user):
        """Record a staff-verified MVP payment without pretending a provider charged it.

        Only a locadora team member can use this transition.  The future
        provider webhook will replace this endpoint for online payments.
        """
        if current_user.role not in {
            UserRoleEnum.PARTNER_MANAGER,
            UserRoleEnum.OPERATOR,
            UserRoleEnum.SUPER_ADMIN,
        }:
            raise HTTPException(status_code=403, detail="Somente a equipe da locadora pode confirmar pagamento presencial")
        reservation = await RentalService.get_reservation(db, reservation_id, current_user)
        if reservation.status != "pending":
            raise HTTPException(status_code=409, detail="A reserva não aceita confirmação de pagamento neste status")
        mode = data.payment_mode or reservation.payment_mode or "full"
        reservation.payment_method = data.method
        reservation.payment_mode = mode
        base_due = float(
            reservation.reservation_fee_amount if mode == "reservation_fee" else reservation.final_total
        )
        surcharge_amount = float(data.surcharge_amount or 0)
        if data.surcharge_percent:
            surcharge_amount = round(base_due * float(data.surcharge_percent) / 100, 2)
        charged_total = round(base_due + surcharge_amount, 2)
        reservation.payment_surcharge_percent = float(data.surcharge_percent or 0)
        reservation.payment_surcharge_amount = surcharge_amount
        reservation.payment_installments = int(data.installments or 1)
        reservation.payment_total_amount = charged_total
        reservation.payment_installment_amount = round(charged_total / reservation.payment_installments, 2)
        if mode == "reservation_fee":
            if reservation.reservation_fee_amount <= 0:
                raise HTTPException(status_code=422, detail="Esta locadora não configurou taxa de reserva")
            reservation.payment_status = "reservation_fee_paid"
            reservation.reservation_fee_status = "paid"
        else:
            reservation.payment_status = "paid"
            reservation.reservation_fee_status = "not_applicable"
        reservation.payment_hold_status = "held"
        reservation.status = "confirmed"
        await db.commit()
        return await RentalService._reservation_with_relations(db, reservation.id)

    @staticmethod
    async def confirm_reservation(db, reservation_id, current_user):
        """Confirm a paid/held reservation from the partner operation queue."""
        if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR, UserRoleEnum.SUPER_ADMIN}:
            raise HTTPException(status_code=403, detail="Somente a equipe da locadora pode confirmar reservas")
        reservation = await RentalService.get_reservation(db, reservation_id, current_user)
        if reservation.status != "pending":
            raise HTTPException(status_code=409, detail="A reserva não está aguardando confirmação")
        if reservation.payment_status not in {"paid", "reservation_fee_paid"}:
            raise HTTPException(status_code=409, detail="A reserva precisa ter pagamento ou taxa de reserva aprovada")
        reservation.status = "confirmed"
        reservation.payment_hold_status = "held"
        await db.commit()
        return await RentalService._reservation_with_relations(db, reservation.id)

    @staticmethod
    async def approve_reservation(db, reservation_id, current_user):
        """Accept a booking waiting for the partner's manual review."""
        if current_user.role not in {
            UserRoleEnum.PARTNER_MANAGER,
            UserRoleEnum.OPERATOR,
            UserRoleEnum.SUPER_ADMIN,
        }:
            raise HTTPException(status_code=403, detail="Somente a equipe da locadora pode aceitar reservas")
        reservation = await RentalService.get_reservation(db, reservation_id, current_user)
        if reservation.status != "pending":
            raise HTTPException(status_code=409, detail="A reserva não está aguardando aceite")
        if reservation.approval_status == "approved":
            return reservation
        # Recheck at the decision moment. Another booking can have been made
        # after the request entered the manual queue.
        vehicle = await db.scalar(select(RentalVehicle).where(
            RentalVehicle.id == reservation.vehicle_id,
            RentalVehicle.company_id == reservation.company_id,
            RentalVehicle.status == "available",
            RentalVehicle.is_active.is_(True),
        ).with_for_update())
        if vehicle is None:
            raise HTTPException(status_code=409, detail="O veículo não está disponível para este período")
        available = await RentalService.list_available_vehicles(
            db,
            reservation.company_id,
            reservation.start_date,
            reservation.end_date,
            None,
            current_user,
            exclude_reservation_id=reservation.id,
        )
        if reservation.vehicle_id not in {row.id for row in available}:
            raise HTTPException(
                status_code=409,
                detail="O veículo deixou de estar disponível para este período",
            )
        reservation.approval_status = "approved"
        await db.commit()
        return await RentalService._reservation_with_relations(db, reservation.id)

    @staticmethod
    async def cancel_reservation(db, reservation_id, current_user):
        reservation = await RentalService.get_reservation(db, reservation_id, current_user)
        if reservation.status in {"checked_in", "completed", "cancelled"}:
            raise HTTPException(status_code=409, detail="Reserva não pode ser cancelada neste status")
        reservation.status = "cancelled"
        # A cancellation fee is only applicable inside the 72-hour window
        # before pickup. The amount remains a snapshot for the refund flow.
        if reservation.payment_status in {"paid", "reservation_fee_paid"}:
            pickup = reservation.start_date
            if pickup.tzinfo is None:
                pickup = pickup.replace(tzinfo=timezone.utc)
            hours_until_pickup = (pickup - datetime.now(timezone.utc)).total_seconds() / 3600
            reservation.cancelled_fee_amount = round(reservation.reservation_fee_amount if hours_until_pickup < 72 else 0, 2)
        if reservation.payment_status != "paid":
            reservation.payment_status = "cancelled"
        vehicle = await db.scalar(select(RentalVehicle).where(RentalVehicle.id == reservation.vehicle_id).with_for_update())
        if vehicle and vehicle.status == "reserved":
            vehicle.status = "available"
        await db.commit()
        return await RentalService._reservation_with_relations(db, reservation.id)

    @staticmethod
    async def checkin(db, data, current_user):
        if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR, UserRoleEnum.SUPER_ADMIN}:
            raise HTTPException(status_code=403, detail="O check-in da locação deve ser realizado pela equipe da locadora")
        if len(data.photos) != 5:
            raise HTTPException(
                status_code=422,
                detail=(
                    "A vistoria exige cinco fotos do veículo: laterais, frente, fundo e painel interno"
                ),
            )
        reservation = await RentalService.get_reservation(db, data.reservation_id, current_user)
        if reservation.status != "confirmed" or reservation.payment_status not in {"paid", "reservation_fee_paid"}:
            raise HTTPException(status_code=409, detail="A reserva precisa estar confirmada e paga antes do check-in")
        profile = await db.scalar(select(RentalCustomerProfile).where(
            RentalCustomerProfile.tenant_id == reservation.tenant_id,
            RentalCustomerProfile.user_id == reservation.user_id,
            RentalCustomerProfile.deleted_at.is_(None),
        ))
        if profile is None or not profile.cnh_document_path:
            raise HTTPException(
                status_code=422,
                detail="Anexe a CNH do condutor antes da retirada do veículo. A reserva continua disponível para concluir esta etapa.",
            )
        if Path(profile.cnh_document_path).suffix.lower() != '.pdf' and not profile.cnh_back_document_path:
            raise HTTPException(status_code=422, detail="Envie frente e verso da CNH antes da retirada do veículo.")
        if profile.cnh_valid_until is None:
            raise HTTPException(status_code=422, detail="Informe a data de validade da CNH antes da retirada do veículo.")
        if profile.cnh_valid_until < date.today():
            raise HTTPException(status_code=422, detail="A CNH do condutor está vencida. Atualize o documento antes da retirada.")
        existing = await db.scalar(select(RentalCheckin).where(RentalCheckin.reservation_id == reservation.id))
        if existing is not None:
            raise HTTPException(status_code=409, detail="A vistoria do veículo já foi registrada")
        row = RentalCheckin(reservation_id=reservation.id, timestamp=datetime.now(timezone.utc), km=data.km, photos=data.photos, items=data.items, notes=data.notes)
        reservation.km_start = data.km or reservation.km_start
        db.add(row)
        await db.commit()
        await db.refresh(row)
        return row

    @staticmethod
    async def checkout(db, data, current_user):
        if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR, UserRoleEnum.SUPER_ADMIN}:
            raise HTTPException(status_code=403, detail="O checkout da locação deve ser realizado pela equipe da locadora")
        if len(data.photos) != 5:
            raise HTTPException(
                status_code=422,
                detail=(
                    "A vistoria de devolução exige cinco fotos do veículo: "
                    "laterais, frente, fundo e painel interno"
                ),
            )
        reservation = await RentalService.get_reservation(db, data.reservation_id, current_user)
        if reservation.status != "checked_in": raise HTTPException(status_code=409, detail="Check-in da locação ainda não foi realizado")
        row = RentalCheckout(reservation_id=reservation.id, timestamp=datetime.now(timezone.utc), km=data.km, photos=data.photos, items=data.items, notes=data.notes, damage_fine=data.damage_fine)
        reservation.status = "completed"; reservation.km_end = data.km
        vehicle = await db.scalar(select(RentalVehicle).where(RentalVehicle.id == reservation.vehicle_id).with_for_update())
        # A devolução não libera o veículo imediatamente. A equipe precisa
        # registrar a conferência breve/limpeza antes de ele voltar ao catálogo.
        if vehicle: vehicle.status = "inspection"
        db.add(row); await db.commit(); await db.refresh(row); return row

    @staticmethod
    async def complete_vehicle_inspection(db, vehicle_id, current_user):
        if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.OPERATOR, UserRoleEnum.SUPER_ADMIN}:
            raise HTTPException(status_code=403, detail="Somente a equipe da locadora pode concluir a revisão")
        row = (await db.execute(
            select(RentalVehicle, RentalCompany.tenant_id).join(RentalCompany).where(
                RentalVehicle.id == vehicle_id,
                RentalCompany.is_active.is_(True),
            )
        )).first()
        vehicle = row[0] if row else None
        tenant_id = row[1] if row else None
        if vehicle is None or (
            current_user.role != UserRoleEnum.SUPER_ADMIN
            and tenant_id != current_user.tenant_id
        ):
            raise HTTPException(status_code=404, detail="Veículo não encontrado")
        if vehicle.status != "inspection":
            raise HTTPException(status_code=409, detail="O veículo não está aguardando revisão")
        vehicle.status = "available"
        await db.commit(); await db.refresh(vehicle)
        return vehicle

    @staticmethod
    async def set_vehicle_status(db, vehicle_id, status, current_user):
        if current_user.role not in {UserRoleEnum.PARTNER_MANAGER, UserRoleEnum.SUPER_ADMIN}:
            raise HTTPException(status_code=403, detail="Somente o gestor pode bloquear ou liberar veículos")
        vehicle = await db.scalar(select(RentalVehicle).where(
            RentalVehicle.id == vehicle_id, RentalVehicle.is_active.is_(True)
        ))
        if vehicle is None:
            raise HTTPException(status_code=404, detail="Veículo não encontrado")
        company = await RentalService.company(db, vehicle.company_id, current_user)
        if current_user.role != UserRoleEnum.SUPER_ADMIN and company.tenant_id != current_user.tenant_id:
            raise HTTPException(status_code=404, detail="Veículo não encontrado")
        if status == "available":
            active_reservation = await db.scalar(select(RentalReservation.id).where(
                RentalReservation.vehicle_id == vehicle.id,
                RentalReservation.status.in_(("confirmed", "checked_in")),
            ))
            if active_reservation:
                raise HTTPException(status_code=409, detail="O veículo possui uma reserva ativa")
        vehicle.status = status
        await db.commit(); await db.refresh(vehicle)
        return vehicle
