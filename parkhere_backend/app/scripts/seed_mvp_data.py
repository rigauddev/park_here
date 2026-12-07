import asyncio
import json
import os
import textwrap
from datetime import datetime, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

from sqlalchemy import delete, select, text

from app.core.database import AsyncSessionLocal, engine
from app.core.security import hash_password
from app.db.base import Base
from app.modules.customer_assets.models import (
    DriverDocument,
    Vehicle,
    WalletPaymentMethod,
)
from app.modules.parkings.models import Parking, ParkingService
from app.modules.parkings.convenience_models import (
    ParkingConvenienceCategory,
    ParkingConvenienceOrder,
    ParkingConvenienceOrderItem,
    ParkingConvenienceProduct,
    ParkingConvenienceSettings,
    ParkingConvenienceSale,
    ParkingConvenienceSaleItem,
)
from app.modules.platform_fees.models import PlatformFee, PartnerPlatformFee
from app.modules.partners.models import PartnerProfile
from app.modules.partners.financial_models import FinancialAccount
from app.modules.partners.operator_assignment_models import OperatorParkingAssignment, OperatorWorkShift
from app.modules.partners.operator_service_assignment_models import OperatorServiceAssignment
from app.modules.partners.work_schedule_models import OperatorWorkProfile
from app.modules.partners.guide_models import GuideParkingLink
from app.modules.partners.affiliate_models import AffiliateServiceLink
from app.modules.partners.guide_service_models import GuideService
from app.modules.partners.permission_profile_models import PartnerPermissionProfile
from app.modules.payments.models import PartnerPaymentAccount
from app.modules.reservations.models import Reservation
from app.modules.rentals.models import (
    RentalCompany,
    RentalCustomerProfile,
    RentalVehicle,
    RentalPlan,
    RentalVehicleGroup,
    RentalMaintenance,
    RentalReservation,
)
from app.modules.sports_fields.models import SportsField, SportsFieldReservation
from app.modules.tourism.models import (
    TourismDeparture,
    TourismFleetItem,
    TourismInventoryItem,
    TourismUnit,
    TourismOffer,
    TourismReservation,
    TourismReservationParticipant,
)
from app.modules.car_wash.models import CarWashUnit, CarWashService
from app.modules.reservations.terms_catalog import TERMS_VERSION, build_terms_snapshot
from app.modules.tenants.models.tenant_model_plan_enum import PlanEnum
from app.modules.tenants.models.tenant_model_status_enum import TenantStatusEnum
from app.modules.tenants.models.tenant_models import Tenant
from app.modules.users.models.user_model import User
from app.modules.users.models.user_model_role_enum import UserRoleEnum

DEFAULT_OPERATOR_PERMISSIONS = [
    "reservations.view",
    "parking_map.view",
    "reservations.create",
    "reservations.cancel_own",
    "checkin.own",
    "checkout.own",
    "payments.receive",
    "tourism.reservations.edit_amount",
]
SEED_VEHICLE_ID = "00000000-0000-0000-0000-000000000001"


def _write_seed_pdf(path: Path, title: str, paragraphs: list[str]) -> None:
    """Write a small, dependency-free PDF used by the demo seed.

    The rental terms endpoint serves this file to the reservation screen.  A
    real partner can replace it through the normal PDF upload flow.
    """
    lines = [title, "", *[line for paragraph in paragraphs for line in textwrap.wrap(paragraph, 92) + [""]]]
    content_lines = ["BT", "/F1 16 Tf", "50 780 Td"]
    for index, line in enumerate(lines):
        escaped = line.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")
        if index == 1:
            content_lines.append("/F1 10 Tf")
        content_lines.append(f"({escaped}) Tj")
        content_lines.append("0 -15 Td")
    content_lines.append("ET")
    stream = "\n".join(content_lines).encode("latin-1", "replace")
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
        b"<< /Length " + str(len(stream)).encode("ascii") + b" >>\nstream\n" + stream + b"\nendstream",
    ]
    pdf = bytearray(b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")
    offsets = [0]
    for number, obj in enumerate(objects, start=1):
        offsets.append(len(pdf))
        pdf.extend(f"{number} 0 obj\n".encode("ascii"))
        pdf.extend(obj)
        pdf.extend(b"\nendobj\n")
    xref_offset = len(pdf)
    pdf.extend(f"xref\n0 {len(objects) + 1}\n".encode("ascii"))
    pdf.extend(b"0000000000 65535 f \n")
    for offset in offsets[1:]:
        pdf.extend(f"{offset:010d} 00000 n \n".encode("ascii"))
    pdf.extend(f"trailer\n<< /Size {len(objects) + 1} /Root 1 0 R >>\nstartxref\n{xref_offset}\n%%EOF\n".encode("ascii"))
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(pdf)


async def _seed_completed_demo_activity(
    *, db, parking, parking_manager, customer, tourism_unit, tourism_demo_tenant,
    tourism_demo_manager, sports_parking, sports_tenant, sports_manager,
    hybrid_tenant, hybrid_parking, hybrid_rental, hybrid_manager,
):
    """Create a small, finished activity set for presentations.

    This helper is deliberately scoped to demo tenants/units.  Homologation
    partners (BP, This is Morro, Lolli and Ituana) remain transaction-free so
    their manual acceptance tests are deterministic.
    """
    now = datetime.now(ZoneInfo("America/Bahia"))
    yesterday = now - timedelta(days=1)
    # The multi-service account is a demo partner. Keep it visible and
    # operable in the demo seed while homologation-only partners stay clean.
    hybrid_tenant.status = TenantStatusEnum.ACTIVE
    hybrid_parking.is_active = True
    hybrid_rental.is_active = True

    # Parking: one reservation with a full lifecycle and one paid booking.
    parking_completed = Reservation(
        parking_id=parking.id, user_id=customer.id, created_by_user_id=parking_manager.id,
        status="completed", checked_in_at=yesterday - timedelta(hours=2),
        checked_out_at=yesterday, hold_expires_at=yesterday,
        estimated_total=52, base_amount=52, services_amount=0,
        platform_fee_amount=1.56, final_total=53.56,
        payment_status="paid", payment_method="pix", payment_confirmed_at=yesterday,
        pricing_plan="daily", spot_type="covered", duration_hours=24,
        terms_version=TERMS_VERSION, terms_locale="pt-BR",
    )
    parking_paid = Reservation(
        parking_id=parking.id, user_id=customer.id, created_by_user_id=parking_manager.id,
        status="confirmed", hold_expires_at=now + timedelta(hours=20),
        estimated_total=40, base_amount=40, services_amount=0,
        platform_fee_amount=1.20, final_total=41.20,
        payment_status="paid", payment_method="credit_card", payment_confirmed_at=now,
        pricing_plan="daily", spot_type="uncovered", duration_hours=24,
        terms_version=TERMS_VERSION, terms_locale="pt-BR",
    )
    db.add_all([parking_completed, parking_paid])

    # Tourism demo: create an offer and a departure only on the demo unit,
    # then leave two paid reservations and their participant records.
    offer = TourismOffer(
        unit_id=tourism_unit.id, name="Volta à Ilha — Demo", offer_type="passeio náutico",
        description="Passeio demonstrativo pelas ilhas do arquipélago de Tinharé.",
        price=350, capacity_per_day=20, duration_minutes=480,
        boarding_instructions="Chegue 30 minutos antes do embarque.",
        itinerary=json.dumps([
            {"label": "Embarque · Porto Central", "estimated_minutes": 0},
            {"label": "Ilha do Farol", "estimated_minutes": 90},
            {"label": "Retorno · Porto Central", "estimated_minutes": 480},
        ]),
        photos=json.dumps(["https://images.unsplash.com/photo-1500530855697-b586d89ba3ee?w=1200"]),
        provider_type="own", agency_commission_per_person=350,
    )
    db.add(offer)
    await db.flush()
    departure = TourismDeparture(
        unit_id=tourism_unit.id, offer_id=offer.id,
        departure_number=f"DEMO-{now.strftime('%Y%m%d')}-01",
        departure_at=yesterday.replace(hour=9, minute=0, second=0, microsecond=0),
        capacity=20, status="completed", operator_id=tourism_demo_manager.id,
        notes="Saída demonstrativa concluída",
    )
    db.add(departure)
    await db.flush()
    tourism_reservations = []
    for index, participant_name in enumerate(("Ana Demo", "Bruno Demo"), start=1):
        reservation = TourismReservation(
            tenant_id=tourism_demo_tenant.id, unit_id=tourism_unit.id,
            offer_id=offer.id, customer_user_id=customer.id,
            scheduled_date=yesterday.date(), departure_id=departure.id, party_size=1,
            agreed_amount=350, payment_mode="pix", payment_status="paid",
            amount_paid=350, reservation_fee_amount=10.50, status="confirmed",
            confirmed_at=yesterday, seller_id=tourism_demo_manager.id,
            confirmed_by_id=tourism_demo_manager.id,
            reservation_number=f"TDM-{now.strftime('%m%d')}-{index:02d}",
            affiliate_commission_amount=0, operator_commission_amount=17.50,
            provider_payout_amount=0, agency_commission_amount=350,
            financial_received_amount=350, financial_recognition_mode="demo_paid",
        )
        db.add(reservation)
        await db.flush()
        db.add(TourismReservationParticipant(
            reservation_id=reservation.id, name=participant_name,
            cpf=f"5299822472{index}", email=f"{participant_name.lower().replace(' ', '.')}@demo.servicehub.test",
            phone="75988887777", payment_amount=350, payment_status="paid",
            paid_at=yesterday, seller_id=tourism_demo_manager.id,
            checked_in_at=yesterday, checkin_code=f"DEMO-QR-{index}",
        ))
        tourism_reservations.append(reservation)

    # Sports demo: use the first field already created for the demo partner.
    field = await db.scalar(select(SportsField).where(SportsField.parking_id == sports_parking.id).order_by(SportsField.created_at))
    if field:
        db.add(SportsFieldReservation(
            tenant_id=sports_tenant.id, parking_id=sports_parking.id, field_id=field.id,
            customer_user_id=customer.id, created_by_id=sports_manager.id,
            starts_at=yesterday.replace(hour=18, minute=0, second=0, microsecond=0),
            ends_at=yesterday.replace(hour=20, minute=0, second=0, microsecond=0),
            status="completed", payment_status="paid", payment_method="pix",
            total_amount=360, checked_in_at=yesterday.replace(hour=18),
            checked_out_at=yesterday.replace(hour=20),
        ))

    # Demo rental: the multi-service demo tenant is intentionally separate
    # from homologation BP, so it can show a completed rental lifecycle.
    demo_vehicle = await db.scalar(select(RentalVehicle).where(RentalVehicle.company_id == hybrid_rental.id).order_by(RentalVehicle.created_at))
    demo_plan = await db.scalar(select(RentalPlan).where(RentalPlan.company_id == hybrid_rental.id).order_by(RentalPlan.created_at))
    if demo_vehicle:
        rental_reservation = RentalReservation(
            tenant_id=hybrid_tenant.id, user_id=customer.id, company_id=hybrid_rental.id,
            vehicle_id=demo_vehicle.id, plan_id=demo_plan.id if demo_plan else None,
            start_date=yesterday - timedelta(days=3), end_date=yesterday,
            total_price=447, base_amount=447, customer_fee_amount=4.47,
            establishment_fee_amount=13.41, platform_fee_amount=17.88,
            final_total=451.47, platform_fee_snapshot=json.dumps([
                {"service_type": "vehicle_rental_customer", "percentage": 1, "fee_amount": 4.47},
                {"service_type": "vehicle_rental_partner", "percentage": 3, "fee_amount": 13.41},
            ]), status="completed", approval_status="approved",
            approval_mode_snapshot="automatic", payment_status="paid",
            payment_method="pix", payment_total_amount=451.47,
            payment_mode="full", payment_hold_status="released",
            reservation_fee_status="paid", protection_code="basic",
            affiliate_commission_amount=0, operator_commission_amount=22.35,
        )
        db.add(rental_reservation)

    # Convenience demo catalog + two finalized sales, attached to demo units.
    category = ParkingConvenienceCategory(tenant_id=parking.tenant_id, name="Lanchonete", subcategory="Bebidas")
    db.add(category)
    await db.flush()
    db.add(ParkingConvenienceSettings(
        parking_id=parking.id, service_type="parking", service_unit_id=parking.id,
        menu_enabled=True, tips_enabled=True, cover_charge_enabled=False,
    ))
    products = [
        ParkingConvenienceProduct(
            parking_id=parking.id, service_type="parking", service_unit_id=parking.id,
            category_id=category.id, category="Lanchonete", subcategory="Bebidas",
            name="Água mineral 500ml", description="Água sem gás.", price=5, barcode="789000009001", stock_quantity=100,
        ),
        ParkingConvenienceProduct(
            parking_id=parking.id, service_type="parking", service_unit_id=parking.id,
            category_id=category.id, category="Lanchonete", subcategory="Bebidas",
            name="Refrigerante lata", description="Lata 350ml.", price=7.5, barcode="789000009002", stock_quantity=80,
        ),
    ]
    db.add_all(products)
    await db.flush()
    for index, product in enumerate(products, start=1):
        sale = ParkingConvenienceSale(
            tenant_id=parking.tenant_id, parking_id=parking.id, service_type="parking",
            service_unit_id=parking.id, operator_id=parking_manager.id,
            payment_method="pix" if index == 1 else "cash", total_amount=product.price,
            cash_received=product.price if index == 2 else None, change_amount=0,
            status="completed", customer_cpf=customer.cpf,
        )
        db.add(sale)
        await db.flush()
        db.add(ParkingConvenienceSaleItem(
            sale_id=sale.id, product_id=product.id, quantity=1,
            unit_price=product.price, total_price=product.price,
        ))


async def seed():
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all)

    # The homologation dataset is intentionally small and deterministic.  Keep
    # the legacy seed helpers below for reference, but use this path by default
    # so local resets never recreate unrelated cities or reservations.
    # The generic/demo command includes completed demo transactions.  The
    # dedicated homologation entry point below intentionally omits them so
    # client acceptance tests start with a clean reservation catalogue.
    await seed_homologation_valenca(include_demo_reservations=True)
    return


async def seed_homologation_valenca(include_demo_reservations: bool = False):
    """Reset and create the multi-service homologation scenario used by QA.

    The visible homologation catalogue contains one partner for each module:
    parking, vehicle rental, sports fields, tourism agency and tour guide.
    Legacy multi-service/Cotia fixtures are kept only as inactive records so
    old foreign-key references remain safe while the public catalogue stays
    deterministic.
    """
    from app.modules.platform_fees.models import PartnerFeatureEntitlement

    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all)
        await conn.execute(text("SET FOREIGN_KEY_CHECKS=0"))
        # Keep alembic's migration history intact; only application data is reset.
        for table in reversed(Base.metadata.sorted_tables):
            if table.name != "alembic_version":
                await conn.execute(delete(table))
        await conn.execute(text("SET FOREIGN_KEY_CHECKS=1"))

    async with AsyncSessionLocal() as db:
        tenant = Tenant(
            name="ParkHere Valença",
            cnpj="11222333000144",
            email="gestor@parkhere.test",
            plan=PlanEnum.PRO,
            status=TenantStatusEnum.ACTIVE,
        )
        db.add(tenant)
        await db.flush()

        rental_tenant = Tenant(
            name="BP Empreendimentos",
            cnpj="22333444000155",
            email="gestor.locadora@servicehub.test",
            plan=PlanEnum.PRO,
            status=TenantStatusEnum.ACTIVE,
        )
        db.add(rental_tenant)
        await db.flush()

        hybrid_tenant = Tenant(
            name="ServiceHub Mobilidade Valença",
            cnpj="55666777000188",
            email="gestor.mobilidade@servicehub.test",
            plan=PlanEnum.PRO,
            status=TenantStatusEnum.SUSPENDED,
        )
        db.add(hybrid_tenant)
        await db.flush()

        # Segunda praça de homologação: Cotia/SP. As coordenadas foram
        # conferidas pelo Nominatim/OpenStreetMap para o endereço informado
        # (Avenida Doutor Odair Pacheco Pedroso, 1393, Vila Montserrat,
        # Cotia). Mantemos Valença intacta e usamos um tenant separado para
        # validar busca por proximidade e isolamento multi-serviço.
        cotia_tenant = Tenant(
            name="ServiceHub Cotia",
            cnpj="66777888000199",
            email="gestor.cotia@servicehub.test",
            plan=PlanEnum.PRO,
            status=TenantStatusEnum.SUSPENDED,
        )
        db.add(cotia_tenant)
        await db.flush()

        sports_tenant = Tenant(
            name="Elite Associações",
            cnpj="77888999000100",
            email="gestor.esportes@servicehub.test",
            plan=PlanEnum.PRO,
            status=TenantStatusEnum.ACTIVE,
        )
        db.add(sports_tenant)
        await db.flush()

        tourism_tenant = Tenant(
            name="This is Morro",
            cnpj="88999000000111",
            email="gestor.turismo@servicehub.test",
            plan=PlanEnum.PRO,
            status=TenantStatusEnum.ACTIVE,
        )
        db.add(tourism_tenant)
        await db.flush()

        tourism_demo_tenant = Tenant(
            name="Morro Experience Turismo",
            cnpj="88999000000129",
            email="gestor.turismo2@servicehub.test",
            plan=PlanEnum.PRO,
            status=TenantStatusEnum.ACTIVE,
        )
        db.add(tourism_demo_tenant)
        await db.flush()

        # Homologação adicional: uma segunda agência e um segundo parceiro de
        # quadras, mantendo os parceiros demo existentes para comparação.
        lolli_tenant = Tenant(
            name="Lolli Turismo",
            cnpj="88999000000137",
            email="lolliturismo@gmail.com",
            plan=PlanEnum.PRO,
            status=TenantStatusEnum.ACTIVE,
        )
        db.add(lolli_tenant)
        await db.flush()

        ituana_tenant = Tenant(
            name="Associação Atlética Ituana",
            cnpj="77888999000117",
            email="ituelitegroup@gmail.com",
            plan=PlanEnum.PRO,
            status=TenantStatusEnum.ACTIVE,
        )
        db.add(ituana_tenant)
        await db.flush()

        # O lava-jato é um parceiro próprio do hub. A lavagem opcional do
        # estacionamento continua existindo como serviço adicional, mas não
        # substitui a unidade e a equipe independentes deste módulo.
        car_wash_tenant = Tenant(
            name="ServiceHub Lava-Jato Valença",
            cnpj="99000111000122",
            email="gestor.lavajato@servicehub.test",
            plan=PlanEnum.PRO,
            status=TenantStatusEnum.ACTIVE,
        )
        db.add(car_wash_tenant)
        await db.flush()

        admin = User(
            name="Administrador ParkHere", firt_name="Administrador",
            email="admin@parkhere.test", password_hash=hash_password("123456"),
            phone="75999990000", phone_verified=True, email_verified=True,
            role=UserRoleEnum.SUPER_ADMIN,
        )
        system_admins = [
            User(name="Luis Paulo Rigaud", firt_name="Luis", email="luisrigaud@gmail.com",
                 password_hash=hash_password("123456"), phone="75992335592",
                 phone_verified=True, email_verified=True, role=UserRoleEnum.SUPER_ADMIN),
            User(name="Matheus Rigaud", firt_name="Matheus", email="rigaudpinheiro@gmail.com",
                 password_hash=hash_password("123456"), phone="75981396867",
                 phone_verified=True, email_verified=True, role=UserRoleEnum.SUPER_ADMIN),
            User(name="Joselito Cerqueira Pinheiro", firt_name="Joselito", email="joselitocp@hotmail.com",
                 password_hash=hash_password("123456"), phone="75988541676",
                 phone_verified=True, email_verified=True, role=UserRoleEnum.SUPER_ADMIN),
        ]
        manager = User(
            tenant_id=tenant.id, name="Gestor ParkHere Valença", firt_name="Gestor",
            email="gestor@parkhere.test", password_hash=hash_password("123456"),
            phone="75999990001", phone_verified=True, email_verified=True,
            role=UserRoleEnum.PARTNER_MANAGER,
        )
        operators = [
            User(
                tenant_id=tenant.id, name=f"Operador {i}", firt_name="Operador",
                email=f"operador{i}@parkhere.test", password_hash=hash_password("123456"),
                phone=f"7599999000{i+1}", phone_verified=True, email_verified=True,
                role=UserRoleEnum.OPERATOR,
                permissions=json.dumps(DEFAULT_OPERATOR_PERMISSIONS),
            ) for i in range(1, 4)
        ]
        customer = User(
            name="Cliente de Homologação", firt_name="Cliente",
            email="cliente@parkhere.test", password_hash=hash_password("123456"),
            phone="75988887777", cpf="52998224725", phone_verified=True, email_verified=True,
            role=UserRoleEnum.CUSTOMER,
        )
        customers = [
            User(name="Cliente Dois", firt_name="Cliente", email="cliente2@servicehub.test",
                 password_hash=hash_password("123456"), phone="75988887778", cpf="11144477735",
                 phone_verified=True, email_verified=True, role=UserRoleEnum.CUSTOMER),
            User(name="Cliente Três", firt_name="Cliente", email="cliente3@servicehub.test",
                 password_hash=hash_password("123456"), phone="12345678909", cpf="12345678909",
                 phone_verified=True, email_verified=True, role=UserRoleEnum.CUSTOMER),
        ]
        rental_manager = User(
            tenant_id=rental_tenant.id, name="Gestor ServiceHub Locadora", firt_name="Gestor",
            email="gestor.locadora@servicehub.test", password_hash=hash_password("123456"),
            phone="75999990100", phone_verified=True, email_verified=True,
            role=UserRoleEnum.PARTNER_MANAGER,
        )
        bp_imports_manager = User(
            tenant_id=rental_tenant.id, name="Gestor BP Importes", firt_name="Gestor",
            email="bpimports@servicehub.com", password_hash=hash_password("123456"),
            phone="75999990109", phone_verified=True, email_verified=True,
            role=UserRoleEnum.PARTNER_MANAGER,
        )
        rental_operators = [
            User(tenant_id=rental_tenant.id, name=f"Operador Locadora {i}", firt_name="Operador",
                 email=f"operador{i}.locadora@servicehub.test", password_hash=hash_password("123456"),
                 phone=f"75999991{i:03d}", phone_verified=True, email_verified=True,
                 role=UserRoleEnum.OPERATOR, permissions=json.dumps(DEFAULT_OPERATOR_PERMISSIONS))
            for i in range(1, 3)
        ]
        hybrid_manager = User(
            tenant_id=hybrid_tenant.id, name="Gestor ServiceHub Mobilidade", firt_name="Gestor",
            email="gestor.mobilidade@servicehub.test", password_hash=hash_password("123456"),
            phone="75999990101", phone_verified=True, email_verified=True,
            role=UserRoleEnum.PARTNER_MANAGER,
        )
        hybrid_operators = [
            User(tenant_id=hybrid_tenant.id, name=f"Operador Mobilidade {i}", firt_name="Operador",
                 email=f"operador{i}.mobilidade@servicehub.test", password_hash=hash_password("123456"),
                 phone=f"75999992{i:03d}", phone_verified=True, email_verified=True,
                 role=UserRoleEnum.OPERATOR, permissions=json.dumps(DEFAULT_OPERATOR_PERMISSIONS))
            for i in range(1, 3)
        ]
        cotia_manager = User(
            tenant_id=cotia_tenant.id, name="Gestor ServiceHub Cotia", firt_name="Gestor",
            email="gestor.cotia@servicehub.test", password_hash=hash_password("123456"),
            phone="11999990200", phone_verified=True, email_verified=True,
            role=UserRoleEnum.PARTNER_MANAGER,
        )
        cotia_operator = User(
            tenant_id=cotia_tenant.id, name="Operador ServiceHub Cotia", firt_name="Operador",
            email="operador.cotia@servicehub.test", password_hash=hash_password("123456"),
            phone="11999990201", phone_verified=True, email_verified=True,
            role=UserRoleEnum.OPERATOR, permissions=json.dumps(DEFAULT_OPERATOR_PERMISSIONS),
        )
        cotia_operator_2 = User(
            tenant_id=cotia_tenant.id, name="Operador ServiceHub Cotia 2", firt_name="Operador",
            email="operador2.cotia@servicehub.test", password_hash=hash_password("123456"),
            phone="11999990202", phone_verified=True, email_verified=True,
            role=UserRoleEnum.OPERATOR, permissions=json.dumps(DEFAULT_OPERATOR_PERMISSIONS),
        )
        sports_manager = User(
            tenant_id=sports_tenant.id, name="Gestor Complexo Esportivo Cotia", firt_name="Gestor",
            email="gestor.esportes@servicehub.test", password_hash=hash_password("123456"),
            phone="11999990300", phone_verified=True, email_verified=True,
            role=UserRoleEnum.PARTNER_MANAGER,
        )
        sports_operator = User(
            tenant_id=sports_tenant.id, name="Operador Complexo Esportivo Cotia", firt_name="Operador",
            email="operador.esportes@servicehub.test", password_hash=hash_password("123456"),
            phone="11999990301", phone_verified=True, email_verified=True,
            role=UserRoleEnum.OPERATOR, permissions=json.dumps(DEFAULT_OPERATOR_PERMISSIONS),
        )
        sports_operator_2 = User(
            tenant_id=sports_tenant.id, name="Operador Complexo Esportivo 2", firt_name="Operador",
            email="operador2.esportes@servicehub.test", password_hash=hash_password("123456"),
            phone="11999990302", phone_verified=True, email_verified=True,
            role=UserRoleEnum.OPERATOR, permissions=json.dumps(DEFAULT_OPERATOR_PERMISSIONS),
        )
        tourism_manager = User(
            tenant_id=tourism_tenant.id, name="Gestor ServiceHub Passeios", firt_name="Gestor",
            email="gestor.turismo@servicehub.test", password_hash=hash_password("123456"),
            phone="75999990400", phone_verified=True, email_verified=True,
            role=UserRoleEnum.PARTNER_MANAGER,
        )
        tourism_owner = User(
            tenant_id=tourism_tenant.id, name="Felipe Cesar", firt_name="Felipe",
            email="felipecesarmsp@gmail.com", password_hash=hash_password("123456"),
            phone="75981407771", cpf="53788352086", phone_verified=True,
            email_verified=True, role=UserRoleEnum.PARTNER_MANAGER,
        )
        tourism_operator = User(
            tenant_id=tourism_tenant.id, name="Operador ServiceHub Passeios", firt_name="Operador",
            email="operador.turismo@servicehub.test", password_hash=hash_password("123456"),
            phone="75999990401", phone_verified=True, email_verified=True,
            role=UserRoleEnum.OPERATOR, permissions=json.dumps(DEFAULT_OPERATOR_PERMISSIONS),
            requires_shift=False,
        )
        tourism_demo_manager = User(
            tenant_id=tourism_demo_tenant.id, name="Gestor Morro Experience", firt_name="Gestor",
            email="gestor.turismo2@servicehub.test", password_hash=hash_password("123456"),
            phone="75999990410", phone_verified=True, email_verified=True,
            role=UserRoleEnum.PARTNER_MANAGER,
        )
        tourism_demo_operator = User(
            tenant_id=tourism_demo_tenant.id, name="Operador Morro Experience", firt_name="Operador",
            email="operador.turismo2@servicehub.test", password_hash=hash_password("123456"),
            phone="75999990411", phone_verified=True, email_verified=True,
            role=UserRoleEnum.OPERATOR, permissions=json.dumps(DEFAULT_OPERATOR_PERMISSIONS),
            requires_shift=False,
        )
        lolli_manager = User(
            tenant_id=lolli_tenant.id, name="Gestor Lolli Turismo", firt_name="Gestor",
            email="lolliturismo@gmail.com", password_hash=hash_password("123456"),
            phone="75999990420", phone_verified=True, email_verified=True,
            role=UserRoleEnum.PARTNER_MANAGER,
        )
        lolli_operator = User(
            tenant_id=lolli_tenant.id, name="Operador Lolli Turismo", firt_name="Operador",
            email="operador.lolli@servicehub.test", password_hash=hash_password("123456"),
            phone="75999990421", phone_verified=True, email_verified=True,
            role=UserRoleEnum.OPERATOR, permissions=json.dumps(DEFAULT_OPERATOR_PERMISSIONS),
            requires_shift=False,
        )
        ituana_manager = User(
            tenant_id=ituana_tenant.id, name="Gestor Associação Atlética Ituana", firt_name="Gestor",
            email="ituelitegroup@gmail.com", password_hash=hash_password("123456"),
            phone="75999990430", phone_verified=True, email_verified=True,
            role=UserRoleEnum.PARTNER_MANAGER,
        )
        ituana_operator = User(
            tenant_id=ituana_tenant.id, name="Operador Associação Atlética Ituana", firt_name="Operador",
            email="operador.ituana@servicehub.test", password_hash=hash_password("123456"),
            phone="75999990431", phone_verified=True, email_verified=True,
            role=UserRoleEnum.OPERATOR, permissions=json.dumps(DEFAULT_OPERATOR_PERMISSIONS),
        )
        car_wash_manager = User(
            tenant_id=car_wash_tenant.id, name="Gestor ServiceHub Lava-Jato", firt_name="Gestor",
            email="gestor.lavajato@servicehub.test", password_hash=hash_password("123456"),
            phone="75999990500", phone_verified=True, email_verified=True,
            role=UserRoleEnum.PARTNER_MANAGER,
        )
        car_wash_operators = [
            User(
                tenant_id=car_wash_tenant.id, name=f"Operador Lava-Jato {index}", firt_name="Operador",
                email=f"operador{index}.lavajato@servicehub.test", password_hash=hash_password("123456"),
                phone=f"7599999050{index}", phone_verified=True, email_verified=True,
                role=UserRoleEnum.OPERATOR, permissions=json.dumps(DEFAULT_OPERATOR_PERMISSIONS),
            )
            for index in range(1, 3)
        ]
        db.add_all([admin, *system_admins, manager, *operators, customer, rental_manager, bp_imports_manager, *rental_operators,
                    hybrid_manager, *hybrid_operators, cotia_manager, cotia_operator, cotia_operator_2,
                    sports_manager, sports_operator, sports_operator_2, tourism_manager,
                    tourism_owner,
                    tourism_operator, tourism_demo_manager, tourism_demo_operator,
                    lolli_manager, lolli_operator, ituana_manager, ituana_operator,
                    car_wash_manager, *car_wash_operators, *customers])
        await db.flush()

        parking = Parking(
            tenant_id=tenant.id, name="ParkHere Valença 24h",
            address="Rua Desembargador Amâncio de Souza, 709, Valença - BA",
            street="Rua Desembargador Amâncio de Souza", number="709",
            neighborhood="Centro", postal_code="45400-000", city="Valença",
            lat=-13.359665, lng=-39.066831, rating=5.0,
            total_spots=50, available_spots=50, covered_spots=20,
            uncovered_spots=30, vip_spots=0, large_spots=0, bus_spots=0,
            pickup_spots=0, moto_home_spots=0, has_covered_area=True,
            has_24h_gate=True, has_security_system=True, is_active=True,
            accepts_guide_affiliates=False, work_regime="three_shifts",
            operating_hours=json.dumps({day: {"open": "00:00", "close": "23:59"}
                                        for day in ("mon", "tue", "wed", "thu", "fri", "sat", "sun")}),
            category_pricing=json.dumps({
                "covered": {"first_hour_price": 14, "additional_hour_price": 7,
                             "daily_price": 52, "weekly_price": 230, "monthly_price": 380},
                "uncovered": {"first_hour_price": 10, "additional_hour_price": 5,
                               "daily_price": 40, "weekly_price": 180, "monthly_price": 300},
            }),
            covered_first_hour_price=14, covered_additional_hour_price=7,
            covered_daily_price=52, covered_weekly_price=230, covered_monthly_price=380,
            uncovered_first_hour_price=10, uncovered_additional_hour_price=5,
            uncovered_daily_price=40, uncovered_weekly_price=180, uncovered_monthly_price=300,
            first_hour_price=10, additional_hour_price=5, daily_price=40,
            weekly_price=180, monthly_price=300,
        )
        db.add(parking)
        await db.flush()
        db.add(ParkingService(
            parking_id=parking.id, code="car_wash", name="Lava-jato",
            description="Lavagem externa opcional", price=30, is_active=True,
        ))
        # Lava-jato é unidade de serviço própria, com parceiro/equipe/fila
        # independentes. O extra legado acima serve apenas para manter a
        # compatibilidade do estacionamento com uma lavagem opcional.
        car_wash = CarWashUnit(
            tenant_id=car_wash_tenant.id,
            name="Lava-jato ServiceHub Valença",
            address="Rua Desembargador Amâncio de Souza, 718, Valença - BA",
            city=parking.city,
            latitude=parking.lat, longitude=parking.lng,
            operating_hours=parking.operating_hours, is_active=True,
        )
        db.add(car_wash)
        await db.flush()
        db.add_all([
            CarWashService(
                unit_id=car_wash.id, name="Lavagem completa",
                description="Lavagem externa, interna e secagem.",
                small_vehicle_price=35, medium_vehicle_price=45,
                large_vehicle_price=60, truck_vehicle_price=95,
                duration_minutes=60,
            ),
            CarWashService(
                unit_id=car_wash.id, name="Lavagem express",
                description="Limpeza externa rápida.",
                small_vehicle_price=20, medium_vehicle_price=25,
                large_vehicle_price=35, truck_vehicle_price=55,
                duration_minutes=30,
            ),
        ])

        hybrid_parking = Parking(
            tenant_id=hybrid_tenant.id, name="ServiceHub Mobilidade Estacionamento",
            address="R. Des. Amâncio de Souza, 709 - Valença - BA, 45400-000",
            street="R. Des. Amâncio de Souza", number="709", neighborhood="Centro",
            postal_code="45400-000", city="Valença", lat=-13.359665, lng=-39.066831,
            rating=4.8, total_spots=24, available_spots=24, covered_spots=10,
            uncovered_spots=14, vip_spots=0, large_spots=0, bus_spots=0,
            pickup_spots=0, moto_home_spots=0, has_covered_area=True,
            has_24h_gate=True, has_security_system=True, is_active=False,
            accepts_guide_affiliates=True, work_regime="three_shifts",
            operating_hours=json.dumps({day: {"open": "00:00", "close": "23:59"}
                                        for day in ("mon", "tue", "wed", "thu", "fri", "sat", "sun")}),
            category_pricing=json.dumps({
                "covered": {"first_hour_price": 14, "additional_hour_price": 7,
                             "daily_price": 52, "weekly_price": 230, "monthly_price": 380},
                "uncovered": {"first_hour_price": 10, "additional_hour_price": 5,
                               "daily_price": 40, "weekly_price": 180, "monthly_price": 300},
            }),
            covered_first_hour_price=14, covered_additional_hour_price=7,
            covered_daily_price=52, covered_weekly_price=230, covered_monthly_price=380,
            uncovered_first_hour_price=10, uncovered_additional_hour_price=5,
            uncovered_daily_price=40, uncovered_weekly_price=180, uncovered_monthly_price=300,
            first_hour_price=10, additional_hour_price=5, daily_price=40,
            weekly_price=180, monthly_price=300,
        )
        db.add(hybrid_parking)
        await db.flush()
        db.add(ParkingService(
            parking_id=hybrid_parking.id, code="vehicle_rental_pickup",
            name="Retirada de veículos alugados",
            description="Retire ou devolva o veículo alugado nesta unidade.",
            price=0, is_active=True,
        ))

        cotia_parking = Parking(
            tenant_id=cotia_tenant.id,
            name="ServiceHub Estacionamento Cotia",
            address="Avenida Doutor Odair Pacheco Pedroso, 1393, Cotia - SP",
            street="Avenida Doutor Odair Pacheco Pedroso", number="1393",
            neighborhood="Vila Montserrat", postal_code="06717-503", city="Cotia",
            lat=-23.628874, lng=-46.909681, rating=4.7,
            total_spots=36, available_spots=36, covered_spots=16, uncovered_spots=20,
            vip_spots=0, large_spots=0, bus_spots=0, pickup_spots=0, moto_home_spots=0,
            has_covered_area=True, has_24h_gate=True, has_security_system=True,
            is_active=False, accepts_guide_affiliates=True, work_regime="commercial",
            operating_hours=json.dumps({
                "mon": {"open": "06:00", "close": "22:00"},
                "tue": {"open": "06:00", "close": "22:00"},
                "wed": {"open": "06:00", "close": "22:00"},
                "thu": {"open": "06:00", "close": "22:00"},
                "fri": {"open": "06:00", "close": "23:00"},
                "sat": {"open": "07:00", "close": "23:00"},
                "sun": {"open": "07:00", "close": "20:00"},
            }),
            category_pricing=json.dumps({
                "covered": {"first_hour_price": 12, "additional_hour_price": 6, "daily_price": 45, "weekly_price": 210, "monthly_price": 360},
                "uncovered": {"first_hour_price": 9, "additional_hour_price": 5, "daily_price": 35, "weekly_price": 175, "monthly_price": 300},
            }),
            covered_first_hour_price=12, covered_additional_hour_price=6,
            covered_daily_price=45, covered_weekly_price=210, covered_monthly_price=360,
            uncovered_first_hour_price=9, uncovered_additional_hour_price=5,
            uncovered_daily_price=35, uncovered_weekly_price=175, uncovered_monthly_price=300,
            first_hour_price=9, additional_hour_price=5, daily_price=35,
            weekly_price=175, monthly_price=300,
        )
        db.add(cotia_parking)
        await db.flush()
        db.add(ParkingService(
            parking_id=cotia_parking.id, code="car_wash", name="Lava-jato",
            description="Lavagem externa sob demanda.", price=35, is_active=True,
        ))

        sports_parking = Parking(
            tenant_id=sports_tenant.id,
            name="Complexo Esportivo ServiceHub Valença",
            address="R. Des. Amâncio de Souza, 709 - Valença - BA, 45400-000",
            street="R. Des. Amâncio de Souza", number="709",
            neighborhood="Centro", postal_code="45400-000", city="Valença",
            lat=-13.359665, lng=-39.066831, rating=4.9,
            total_spots=0, available_spots=0, covered_spots=0, uncovered_spots=0,
            vip_spots=0, large_spots=0, bus_spots=0, pickup_spots=0, moto_home_spots=0,
            has_24h_gate=True, has_security_system=True, is_active=True,
            work_regime="commercial",
            operating_hours=json.dumps({
                "mon": {"open": "07:00", "close": "23:00"},
                "tue": {"open": "07:00", "close": "23:00"},
                "wed": {"open": "07:00", "close": "23:00"},
                "thu": {"open": "07:00", "close": "23:00"},
                "fri": {"open": "07:00", "close": "23:00"},
                "sat": {"open": "07:00", "close": "23:00"},
                "sun": {"open": "08:00", "close": "20:00"},
            }),
        )
        db.add(sports_parking)
        await db.flush()
        ituana_parking = Parking(
            tenant_id=ituana_tenant.id, name="Associação Atlética Ituana — Quadras",
            address="R. Des. Amâncio de Souza, 709 - Valença - BA, 45400-000",
            city="Valença", lat=-13.360200, lng=-39.068100,
            total_spots=0, available_spots=0, covered_spots=0, uncovered_spots=0,
            is_active=True, accepts_guide_affiliates=True,
            operating_hours=json.dumps({day: {"open": "06:00", "close": "23:00"}
                                        for day in ("mon", "tue", "wed", "thu", "fri", "sat", "sun")}),
        )
        db.add(ituana_parking)
        await db.flush()
        db.add_all([
            SportsField(tenant_id=ituana_tenant.id, parking_id=ituana_parking.id,
                        name="Campo Society Ituana", field_type="society",
                        description="Campo society com iluminação.", capacity=14, price_per_hour=120),
            SportsField(tenant_id=ituana_tenant.id, parking_id=ituana_parking.id,
                        name="Quadra Poliesportiva Ituana", field_type="multi_sport",
                        description="Quadra para futsal, vôlei e basquete.", capacity=20, price_per_hour=100),
        ])
        db.add(OperatorParkingAssignment(operator_id=ituana_operator.id, parking_id=ituana_parking.id))
        sports_fields = [
            ("Quadra Society", "society", "Campo society com gramado sintético e iluminação.", 14, 180),
            ("Campo de Futebol", "football", "Campo oficial para partidas e treinos.", 22, 260),
            ("Quadra de Futsal", "futsal", "Quadra coberta com marcação oficial.", 14, 140),
            ("Quadra de Basquete", "basketball", "Quadra para jogos de basquete 3x3 ou 5x5.", 12, 120),
            ("Quadra de Vôlei", "volleyball", "Quadra para vôlei de quadra.", 14, 120),
            ("Quadra de Futevôlei", "footvolley", "Quadra de areia para futevôlei.", 8, 110),
            ("Quadra de Beach Tennis", "beach_tennis", "Quadra de areia para beach tennis.", 6, 95),
            ("Quadra de Tênis", "tennis", "Quadra de tênis com iluminação noturna.", 4, 100),
        ]
        db.add_all([
            SportsField(
                tenant_id=sports_tenant.id, parking_id=sports_parking.id,
                name=name, field_type=field_type, description=description,
                capacity=capacity, price_per_hour=price,
            )
            for name, field_type, description, capacity, price in sports_fields
        ])
        db.add(OperatorParkingAssignment(operator_id=sports_operator.id, parking_id=sports_parking.id))
        db.add(OperatorWorkProfile(operator_id=sports_operator.id, parking_id=sports_parking.id,
                                   daily_hours=8, lunch_minutes=60, work_modality="commercial",
                                   days_off="[]", bank_hours=0))
        sports_day = datetime.now(ZoneInfo("America/Sao_Paulo")).replace(hour=14, minute=0, second=0, microsecond=0, tzinfo=None)
        db.add(OperatorWorkShift(operator_id=sports_operator.id, parking_id=sports_parking.id,
                                 starts_at=sports_day, ends_at=sports_day + timedelta(hours=8)))
        db.add(OperatorParkingAssignment(operator_id=sports_operator_2.id, parking_id=sports_parking.id))
        db.add(OperatorWorkProfile(operator_id=sports_operator_2.id, parking_id=sports_parking.id,
                                   daily_hours=8, lunch_minutes=60, work_modality="commercial",
                                   days_off="[]", bank_hours=0))
        db.add(OperatorWorkShift(operator_id=sports_operator_2.id, parking_id=sports_parking.id,
                                 starts_at=sports_day + timedelta(hours=8),
                                 ends_at=sports_day + timedelta(hours=16)))

        db.add(PartnerProfile(
            tenant_id=tenant.id, service_type="parking", company_name="ParkHere Valença",
            cnpj=tenant.cnpj, document_type="cnpj", document_number=tenant.cnpj,
            registration_status="active", responsible_name=manager.name,
            approval_status="approved",
        ))
        db.add(PartnerProfile(
            tenant_id=rental_tenant.id, service_type="vehicle_rental",
            company_name="BP Empreendimentos", cnpj=rental_tenant.cnpj,
            document_type="cnpj", document_number=rental_tenant.cnpj,
            registration_status="active", responsible_name=rental_manager.name,
            approval_status="approved",
        ))
        db.add(PartnerProfile(
            tenant_id=hybrid_tenant.id, service_type="parking",
            company_name="ServiceHub Mobilidade Valença", cnpj=hybrid_tenant.cnpj,
            document_type="cnpj", document_number=hybrid_tenant.cnpj,
            registration_status="active", responsible_name=hybrid_manager.name,
            approval_status="suspended",
        ))
        db.add(PartnerProfile(
            tenant_id=cotia_tenant.id, service_type="parking",
            company_name="ServiceHub Estacionamento Cotia", cnpj=cotia_tenant.cnpj,
            document_type="cnpj", document_number=cotia_tenant.cnpj,
            registration_status="active", responsible_name=cotia_manager.name,
            city="Cotia", latitude=-23.628874, longitude=-46.909681,
            approval_status="suspended",
        ))
        db.add(PartnerProfile(
            tenant_id=sports_tenant.id, service_type="sports_field",
            company_name="Elite Associações", cnpj=sports_tenant.cnpj,
            document_type="cnpj", document_number=sports_tenant.cnpj,
            registration_status="active", responsible_name=sports_manager.name,
            city="Valença", latitude=-13.359665, longitude=-39.066831,
            approval_status="approved",
        ))
        db.add(PartnerProfile(
            tenant_id=tourism_tenant.id, service_type="tourism_company",
            company_name="This is Morro", cnpj=tourism_tenant.cnpj,
            document_type="cnpj", document_number=tourism_tenant.cnpj,
            registration_status="active", responsible_name=tourism_owner.name,
            city="Valença", latitude=-13.359665, longitude=-39.066831,
            approval_status="approved",
        ))
        db.add(PartnerProfile(
            tenant_id=tourism_demo_tenant.id, service_type="tourism_company",
            company_name="Morro Experience Turismo", cnpj=tourism_demo_tenant.cnpj,
            document_type="cnpj", document_number=tourism_demo_tenant.cnpj,
            registration_status="active", responsible_name=tourism_demo_manager.name,
            city="Valença", latitude=-13.361100, longitude=-39.065700,
            approval_status="approved",
        ))
        db.add(PartnerProfile(
            tenant_id=lolli_tenant.id, service_type="tourism_company",
            company_name="Lolli Turismo", cnpj=lolli_tenant.cnpj,
            document_type="cnpj", document_number=lolli_tenant.cnpj,
            registration_status="active", responsible_name=lolli_manager.name,
            city="Valença", latitude=-13.358900, longitude=-39.067400,
            approval_status="approved",
        ))
        db.add(PartnerProfile(
            tenant_id=ituana_tenant.id, service_type="sports_field",
            company_name="Associação Atlética Ituana", cnpj=ituana_tenant.cnpj,
            document_type="cnpj", document_number=ituana_tenant.cnpj,
            registration_status="active", responsible_name=ituana_manager.name,
            city="Valença", latitude=-13.360200, longitude=-39.068100,
            approval_status="approved",
        ))
        db.add(PartnerProfile(
            tenant_id=car_wash_tenant.id, service_type="car_wash",
            company_name="ServiceHub Lava-Jato Valença", cnpj=car_wash_tenant.cnpj,
            document_type="cnpj", document_number=car_wash_tenant.cnpj,
            registration_status="active", responsible_name=car_wash_manager.name,
            city="Valença", latitude=-13.3592, longitude=-39.0662,
            approval_status="approved",
        ))
        tourism_unit = TourismUnit(
            tenant_id=tourism_tenant.id, name="This is Morro",
            unit_kind="matrix",
            responsible_name=tourism_owner.name, document_type="cnpj",
            document_number=tourism_tenant.cnpj,
            address="R. Des. Amâncio de Souza, 709 - Valença - BA, 45400-000",
            street="R. Des. Amâncio de Souza", number="709", neighborhood="Centro",
            postal_code="45400-000", city="Valença", latitude=-13.359665,
            longitude=-39.066831, description="Passeios e experiências turísticas.",
            whatsapp_phone="557599990400", accepts_affiliates=True,
            affiliate_commission_type="percentage", affiliate_commission_value=10,
            operator_commission_type="percentage", operator_commission_value=5,
        )
        db.add(tourism_unit)
        await db.flush()
        db.add(OperatorServiceAssignment(
            operator_id=tourism_operator.id,
            service_type="tourism_company",
            service_unit_id=tourism_unit.id,
        ))
        tourism_demo_unit = TourismUnit(
            tenant_id=tourism_demo_tenant.id, name="Morro Experience Turismo",
            unit_kind="matrix", responsible_name=tourism_demo_manager.name,
            document_type="cnpj", document_number=tourism_demo_tenant.cnpj,
            address="R. Des. Amâncio de Souza, 709 - Valença - BA, 45400-000",
            street="R. Des. Amâncio de Souza", number="709", neighborhood="Centro",
            postal_code="45400-000", city="Valença", latitude=-13.361100,
            longitude=-39.065700, description="Agência de turismo e experiências.",
            whatsapp_phone="557599990410", accepts_affiliates=True,
            affiliate_commission_type="percentage", affiliate_commission_value=10,
            operator_commission_type="percentage", operator_commission_value=5,
        )
        db.add(tourism_demo_unit)
        await db.flush()
        db.add(OperatorServiceAssignment(
            operator_id=tourism_demo_operator.id,
            service_type="tourism_company",
            service_unit_id=tourism_demo_unit.id,
        ))
        lolli_unit = TourismUnit(
            tenant_id=lolli_tenant.id, name="Lolli Turismo",
            unit_kind="matrix", responsible_name=lolli_manager.name,
            document_type="cnpj", document_number=lolli_tenant.cnpj,
            address="R. Des. Amâncio de Souza, 709 - Valença - BA, 45400-000",
            street="R. Des. Amâncio de Souza", number="709", neighborhood="Centro",
            postal_code="45400-000", city="Valença", latitude=-13.358900,
            longitude=-39.067400, description="Passeios e roteiros da Lolli Turismo.",
            whatsapp_phone="557599990420", accepts_affiliates=True,
            affiliate_commission_type="percentage", affiliate_commission_value=10,
            operator_commission_type="percentage", operator_commission_value=5,
        )
        db.add(lolli_unit)
        await db.flush()
        db.add(OperatorServiceAssignment(
            operator_id=lolli_operator.id, service_type="tourism_company",
            service_unit_id=lolli_unit.id,
        ))
        tourism_boat = TourismFleetItem(
            tenant_id=tourism_tenant.id, unit_id=tourism_unit.id,
            transport_mode="aquatic", category="lancha", name="Lancha Brisa Azul",
            serial_number="BA-7845", registration_number="BR-VAL-001",
            passenger_capacity=12, crew_capacity=2, fuel_capacity_liters=220,
            engine_brand="Yamaha", engine_model="F200", is_active=True,
        )
        tourism_van = TourismFleetItem(
            tenant_id=tourism_tenant.id, unit_id=tourism_unit.id,
            transport_mode="terrestrial", category="van", name="Van ServiceHub",
            serial_number="VAN-2026-01", passenger_capacity=15, crew_capacity=1,
            fuel_capacity_liters=70, engine_brand="Mercedes-Benz", engine_model="Sprinter",
            is_active=True,
        )
        tourism_boat_two = TourismFleetItem(
            tenant_id=tourism_tenant.id, unit_id=tourism_unit.id,
            transport_mode="aquatic", category="lancha", name="Lancha Mar Azul",
            serial_number="BA-7846", registration_number="BR-VAL-002",
            passenger_capacity=14, crew_capacity=2, fuel_capacity_liters=240,
            engine_brand="Yamaha", engine_model="F225", is_active=True,
        )
        tourism_partner_boat_one = TourismFleetItem(
            tenant_id=tourism_tenant.id, unit_id=tourism_unit.id,
            transport_mode="aquatic", category="barco", name="Barco Ilha Serena",
            ownership_type="partner", partner_name="Náutica Baía Azul",
            partner_contact="557599991100", serial_number="PAR-VAL-101",
            passenger_capacity=18, crew_capacity=2, fuel_capacity_liters=300,
            engine_brand="Mercury", engine_model="150 EFI", is_active=True,
        )
        tourism_partner_boat_two = TourismFleetItem(
            tenant_id=tourism_tenant.id, unit_id=tourism_unit.id,
            transport_mode="aquatic", category="lancha", name="Lancha Costa Dourada",
            ownership_type="partner", partner_name="Costa Dourada Passeios",
            partner_contact="557599992200", serial_number="PAR-VAL-102",
            passenger_capacity=10, crew_capacity=2, fuel_capacity_liters=180,
            engine_brand="Yamaha", engine_model="F150", is_active=True,
        )
        tourism_partner_boat_three = TourismFleetItem(
            tenant_id=tourism_tenant.id, unit_id=tourism_unit.id,
            transport_mode="aquatic", category="balsa", name="Balsa Encantos da Baía",
            ownership_type="partner", partner_name="Travessias do Sul",
            partner_contact="557599993300", serial_number="PAR-VAL-103",
            passenger_capacity=30, crew_capacity=3, fuel_capacity_liters=450,
            engine_brand="Volvo Penta", engine_model="D4", is_active=True,
        )
        tourism_quad = TourismFleetItem(
            tenant_id=tourism_tenant.id, unit_id=tourism_unit.id,
            transport_mode="terrestrial", category="quadriciclo",
            name="Quadriciclo Morro Adventure", serial_number="QUAD-VAL-001",
            passenger_capacity=2, crew_capacity=0, is_active=True,
        )
        db.add_all([
            tourism_boat, tourism_boat_two, tourism_partner_boat_one,
            tourism_partner_boat_two, tourism_partner_boat_three, tourism_van,
            tourism_quad,
        ])
        await db.flush()
        db.add(TourismInventoryItem(
            tenant_id=tourism_tenant.id, unit_id=tourism_unit.id,
            name="Gasolina náutica", unit="litro", quantity=800,
            minimum_quantity=180, is_active=True,
        ))
        tourism_island_offer = TourismOffer(
            unit_id=tourism_unit.id, name="Volta à Ilha", price=350,
            offer_type="passeio de barco",
            description="Conhecemos ilhas no arquipélago de Tinharé em passeio de lancha.",
            capacity_per_day=84, duration_minutes=480, fleet_id=tourism_boat.id,
            fleet_ids=json.dumps([
                tourism_boat.id, tourism_boat_two.id, tourism_partner_boat_one.id,
                tourism_partner_boat_two.id, tourism_partner_boat_three.id,
            ]),
            fuel_liters_per_trip=85, crew_capacity=2,
            boarding_instructions="Apresente-se no Porto Central 30 minutos antes do embarque. Documento com foto é obrigatório. Colete salva-vidas disponível mediante solicitação.",
            max_discount_percent=10,
            itinerary=json.dumps([
                {"label": "Embarque · Porto Central", "estimated_minutes": 0},
                {"label": "Navegação · Ilha das Pedras", "estimated_minutes": 30},
                {"label": "Parada · Ilha do Farol", "estimated_minutes": 60},
                {"label": "Retorno · Porto Central", "estimated_minutes": 120},
            ]),
            photos=json.dumps(["https://images.unsplash.com/photo-1500530855697-b586d89ba3ee?w=1200", "https://images.unsplash.com/photo-1507527276853-7e0ea8f6a2c1?w=1200"]), questionnaire=json.dumps([
                {"key": "observacoes", "label": "Observações"},
            ]),
        )
        tourism_crossing_offer = TourismOffer(
            unit_id=tourism_unit.id, name="Travessia para a ilha", price=95,
            provider_type="partner", provider_name="Barcos Parceiros Tinharé",
            agency_commission_per_person=15,
            offer_type="passagem de barco",
            description="Passagem com embarque no Porto Central e QR Code para conferência.",
            capacity_per_day=42, duration_minutes=90, fleet_id=tourism_boat.id,
            fleet_ids=json.dumps([
                tourism_boat.id, tourism_boat_two.id, tourism_partner_boat_one.id,
            ]),
            fuel_liters_per_trip=20, crew_capacity=2,
            boarding_instructions="Chegue ao Porto Central 20 minutos antes do horário. Apresente documento e QR de embarque.",
            max_discount_percent=5,
            itinerary=json.dumps([
                {"label": "Embarque · Porto Central", "estimated_minutes": 0},
                {"label": "Travessia", "estimated_minutes": 45},
                {"label": "Desembarque · Ilha", "estimated_minutes": 90},
            ]),
            photos=json.dumps(["https://images.unsplash.com/photo-1544551763-46a013bb70d5?w=1200", "https://images.unsplash.com/photo-1500534623283-312aade485b7?w=1200"]), questionnaire=json.dumps([
                {"key": "documento", "label": "Documento do passageiro"},
            ]),
        )
        tourism_land_offer = TourismOffer(
            unit_id=tourism_unit.id, name="Rota histórica terrestre",
            price=120, offer_type="passeio terrestre",
            description="Caminhada guiada pelo centro histórico e pelos mirantes de Valença.",
            capacity_per_day=15, duration_minutes=180, fleet_id=tourism_van.id,
            boarding_instructions="Encontre o guia no Centro Histórico 15 minutos antes do início.",
            max_discount_percent=10,
            fleet_ids=json.dumps([tourism_van.id]),
            itinerary=json.dumps([
                {"label": "Encontro · Centro histórico", "estimated_minutes": 0},
                {"label": "Mirante da cidade", "estimated_minutes": 55},
                {"label": "Retorno", "estimated_minutes": 180},
            ]),
            photos=json.dumps([
                "https://images.unsplash.com/photo-1500534623283-312aade485b7?w=1200",
                "https://images.unsplash.com/photo-1526772662000-3f88f10405ff?w=1200",
            ]),
            questionnaire=json.dumps([{"key": "observacoes", "label": "Observações"}]),
        )
        tourism_4x4_offer = TourismOffer(
            unit_id=tourism_unit.id, name="Passeio de 4x4", price=130,
            offer_type="passeio terrestre",
            description="Passeio pela ilha em veículo 4x4, com acompanhamento local.",
            capacity_per_day=tourism_van.passenger_capacity, duration_minutes=240,
            fleet_id=tourism_van.id, fleet_ids=json.dumps([tourism_van.id]),
            fuel_liters_per_trip=35, crew_capacity=1,
            boarding_instructions="Encontre o operador no ponto combinado 15 minutos antes da saída.",
            max_discount_percent=10,
            itinerary=json.dumps([
                {"label": "Embarque · Ponto de encontro", "estimated_minutes": 0},
                {"label": "Roteiro pela ilha", "estimated_minutes": 120},
                {"label": "Retorno · Ponto de encontro", "estimated_minutes": 240},
            ]),
            photos=json.dumps([
                "https://images.unsplash.com/photo-1533473359331-0135ef1b58bf?w=1200",
                "https://images.unsplash.com/photo-1519003722824-194d4455a60c?w=1200",
            ]),
            questionnaire=json.dumps([{"key": "observacoes", "label": "Observações"}]),
        )
        tourism_quad_offer = TourismOffer(
            unit_id=tourism_unit.id, name="Passeio de Quadriciclo", price=350,
            offer_type="passeio de quadriciclo",
            description=(
                "Passeio compartilhado de quadriciclo para duas pessoas por máquina. "
                "Para uso individual (uma pessoa), o valor é R$ 550."
            ),
            capacity_per_day=tourism_quad.passenger_capacity, duration_minutes=180,
            fleet_id=tourism_quad.id, fleet_ids=json.dumps([tourism_quad.id]),
            boarding_instructions="Retire o quadriciclo no ponto de encontro 20 minutos antes da saída.",
            max_discount_percent=5,
            itinerary=json.dumps([
                {"label": "Instruções e saída", "estimated_minutes": 0},
                {"label": "Passeio pela ilha", "estimated_minutes": 90},
                {"label": "Retorno · Ponto de encontro", "estimated_minutes": 180},
            ]),
            photos=json.dumps([
                "https://images.unsplash.com/photo-1558981806-ec527fa84c39?w=1200",
                "https://images.unsplash.com/photo-1558980664-10ea7d8f4f16?w=1200",
            ]),
            questionnaire=json.dumps([{"key": "observacoes", "label": "Observações"}]),
        )
        tourism_air_offer = TourismOffer(
            unit_id=tourism_unit.id, name="Sobrevoo panorâmico",
            price=390, offer_type="passeio aéreo",
            description="Experiência aérea com vista panorâmica da costa e das ilhas.",
            capacity_per_day=3, duration_minutes=45,
            photos=json.dumps([
                "https://images.unsplash.com/photo-1436491865332-7a61a109cc05?w=1200",
                "https://images.unsplash.com/photo-1474302770737-173ee21bab63?w=1200",
            ]),
            questionnaire=json.dumps([{"key": "peso", "label": "Peso aproximado"}]),
        )
        db.add_all([
            tourism_island_offer,
            tourism_crossing_offer,
            tourism_land_offer,
            tourism_4x4_offer,
            tourism_quad_offer,
            tourism_air_offer,
        ])
        await db.flush()
        tourism_seed_day = datetime.now(ZoneInfo("America/Bahia")).replace(hour=0, minute=0, second=0, microsecond=0) + timedelta(days=1)
        tourism_date_code = tourism_seed_day.strftime("%Y%m%d")
        db.add_all([
            TourismDeparture(departure_number=f"PS-{tourism_date_code}-01", unit_id=tourism_unit.id, offer_id=tourism_island_offer.id, fleet_id=tourism_boat.id, operator_id=tourism_operator.id, departure_at=tourism_seed_day.replace(hour=8), capacity=12, notes="Saída da manhã"),
            TourismDeparture(departure_number=f"PS-{tourism_date_code}-02", unit_id=tourism_unit.id, offer_id=tourism_island_offer.id, fleet_id=tourism_boat_two.id, operator_id=tourism_operator.id, departure_at=tourism_seed_day.replace(hour=8), capacity=14, notes="Saída da manhã"),
            TourismDeparture(departure_number=f"PS-{tourism_date_code}-03", unit_id=tourism_unit.id, offer_id=tourism_island_offer.id, fleet_id=tourism_partner_boat_one.id, operator_id=tourism_operator.id, departure_at=tourism_seed_day.replace(hour=8), capacity=18, notes="Operação parceira · saída da manhã"),
            TourismDeparture(departure_number=f"PS-{tourism_date_code}-04", unit_id=tourism_unit.id, offer_id=tourism_island_offer.id, fleet_id=tourism_partner_boat_two.id, operator_id=tourism_operator.id, departure_at=tourism_seed_day.replace(hour=14), capacity=10, notes="Operação parceira · saída da tarde"),
            TourismDeparture(departure_number=f"PS-{tourism_date_code}-05", unit_id=tourism_unit.id, offer_id=tourism_island_offer.id, fleet_id=tourism_partner_boat_three.id, operator_id=tourism_operator.id, departure_at=tourism_seed_day.replace(hour=14), capacity=30, notes="Operação parceira · saída da tarde"),
            TourismDeparture(departure_number=f"PS-{tourism_date_code}-06", unit_id=tourism_unit.id, offer_id=tourism_crossing_offer.id, fleet_id=tourism_boat.id, operator_id=tourism_operator.id, departure_at=tourism_seed_day.replace(hour=10), capacity=12, notes="Travessia Porto Central"),
            TourismDeparture(departure_number=f"PS-{tourism_date_code}-07", unit_id=tourism_unit.id, offer_id=tourism_land_offer.id, fleet_id=tourism_van.id, operator_id=tourism_operator.id, departure_at=tourism_seed_day.replace(hour=9), capacity=15, notes="Roteiro histórico"),
            TourismDeparture(departure_number=f"PS-{tourism_date_code}-08", unit_id=tourism_unit.id, offer_id=tourism_4x4_offer.id, fleet_id=tourism_van.id, operator_id=tourism_operator.id, departure_at=tourism_seed_day.replace(hour=10), capacity=15, notes="Passeio pela ilha em 4x4"),
            TourismDeparture(departure_number=f"PS-{tourism_date_code}-09", unit_id=tourism_unit.id, offer_id=tourism_quad_offer.id, fleet_id=tourism_quad.id, operator_id=tourism_operator.id, departure_at=tourism_seed_day.replace(hour=9), capacity=2, notes="Passeio compartilhado · duas pessoas por máquina"),
        ])
        # Conveniência/Lanchonete de homologação: catálogo, estoque e uma
        # comanda em aberto para o operador validar o PDV sem criar dados
        # manualmente antes do primeiro teste.
        convenience_settings = ParkingConvenienceSettings(
            parking_id=cotia_parking.id, menu_enabled=True,
            cover_charge_enabled=True, cover_charge_required=False,
            cover_charge=8.0, waiter_service_enabled=True,
            waiter_service_required=False, waiter_service_percent=10.0,
            tips_enabled=True, tip_food_enabled=True, tip_service_enabled=True,
        )
        db.add(convenience_settings)
        snack_category = ParkingConvenienceCategory(
            tenant_id=cotia_tenant.id, name="Lanchonete", subcategory="Lanches"
        )
        drink_category = ParkingConvenienceCategory(
            tenant_id=cotia_tenant.id, name="Lanchonete", subcategory="Bebidas"
        )
        db.add_all([snack_category, drink_category])
        await db.flush()
        snack_products = [
            ParkingConvenienceProduct(
                parking_id=cotia_parking.id,
                category_id=snack_category.id, category="Lanchonete", subcategory="Lanches",
                name="X-burger", description="Pão, hambúrguer, queijo e salada.",
                price=24.90, barcode="7890000000010", stock_quantity=50,
            ),
            ParkingConvenienceProduct(
                parking_id=cotia_parking.id,
                category_id=drink_category.id, category="Lanchonete", subcategory="Bebidas",
                name="Água mineral 500ml", description="Água sem gás.",
                price=5.00, barcode="7890000000027", stock_quantity=100,
            ),
            ParkingConvenienceProduct(
                parking_id=cotia_parking.id,
                category_id=drink_category.id, category="Lanchonete", subcategory="Bebidas",
                name="Refrigerante lata", description="Lata 350ml.",
                price=7.50, barcode="7890000000034", stock_quantity=80,
            ),
        ]
        db.add_all(snack_products)
        await db.flush()
        convenience_order = ParkingConvenienceOrder(
            tenant_id=cotia_tenant.id, parking_id=cotia_parking.id,
            operator_id=cotia_operator.id, customer_user_id=customer.id,
            customer_name=customer.name, customer_cpf=customer.cpf,
            customer_phone=customer.phone, status="open",
            subtotal=round(24.90 + 5.00, 2), total_amount=round(24.90 + 5.00, 2),
        )
        db.add(convenience_order)
        await db.flush()
        db.add_all([
            ParkingConvenienceOrderItem(order_id=convenience_order.id,
                                        product_id=snack_products[0].id, quantity=1,
                                        unit_price=24.90, total_price=24.90),
            ParkingConvenienceOrderItem(order_id=convenience_order.id,
                                        product_id=snack_products[1].id, quantity=1,
                                        unit_price=5.00, total_price=5.00),
        ])
        paid_order = ParkingConvenienceOrder(
            tenant_id=cotia_tenant.id, parking_id=cotia_parking.id,
            operator_id=cotia_operator.id, customer_user_id=customer.id,
            customer_name=customer.name, customer_cpf=customer.cpf,
            customer_phone=customer.phone, status="paid", payment_method="pix",
            subtotal=7.50, total_amount=7.50,
            paid_at=datetime.now(ZoneInfo("America/Sao_Paulo")),
        )
        db.add(paid_order)
        await db.flush()
        db.add(ParkingConvenienceOrderItem(
            order_id=paid_order.id, product_id=snack_products[2].id,
            quantity=1, unit_price=7.50, total_price=7.50,
        ))

        # A locadora is a separate partner account. Its fleet remains isolated
        # from parking inventory while the platform can consolidate reports.
        insurance_policy_items = [
            "Proteção para colisão: reparação ou ressarcimento do veículo protegido em caso de colisão (GPPM, cláusula 4.1).",
            "Roubo ou furto qualificado: cobertura do veículo em caso de roubo ou furto qualificado.",
            "Queda de objetos, raios, vendaval, terremoto, alagamento, enchente ou inundação por água doce.",
            "Incêndio ou explosão acidentais e ressarcimento integral em caso de perda total.",
            "Cobertura de para-brisas e vidros completos, conforme carência e limites do plano.",
            "Carro reserva por até 10 diárias em caso de sinistro.",
            "Cobertura de veículo terceiro até R$ 70.000,00.",
            "Auxílio funeral até R$ 5.000,00 para o associado.",
            "Guincho ilimitado em caso de sinistro e até 400 km após pane elétrica ou mecânica.",
            "Socorro elétrico ou mecânico, guincho após pane seca e troca de pneus até 100 km.",
            "Serviço de chaveiro e meio de transporte alternativo, conforme limites do manual 24 horas.",
            "Guarda temporária do veículo rebocado por até 1 dia útil.",
            "Viagem de retorno ao domicílio, hospedagem limitada e transmissão de até duas mensagens.",
            "Remoção hospitalar, motorista substituto, transporte para retirada e acompanhante em sinistro.",
            "Traslado de corpo em caso de falecimento relacionado ao sinistro.",
            "APP para até cinco passageiros: morte ou invalidez até R$ 10.000,00 e despesas médicas até R$ 2.000,00.",
        ]
        rental_company = RentalCompany(
            tenant_id=rental_tenant.id,
            name="BP Empreendimentos",
            service_type="vehicle_rental",
            unit_kind="matrix",
            address="Rua Desembargador Amâncio de Souza, 709, Valença - BA",
            city="Valença",
            latitude=-13.3703,
            longitude=-39.0731,
            cnpj=rental_tenant.cnpj,
            is_active=True,
            settings_json=json.dumps({
                "reservation_approval_mode": "automatic",
                "reservation_fee_mode": "percentage",
                "reservation_fee_value": 50,
                "refund_deadline_hours": 72,
                "after_deadline_policy": "credit_70",
                "daily_validity_hours": 24,
                "excess_hour_amount": 50,
                "included_km_per_day": 300,
                "included_km_per_month": 5000,
                "excess_km_amount": 1,
                "deposit_amount": 1000,
                "minimum_motorcycle_days": 2,
                "rental_requirements": [
                    "CNH válida",
                    "Habilitação há no mínimo 2 anos",
                    "Comprovante de residência",
                ],
                "delivery_and_return_rules": [
                    "O veículo é entregue lavado e deve ser devolvido lavado.",
                    "A devolução suja gera cobrança do valor correspondente à lavagem.",
                    "Não há reembolso de combustível.",
                ],
                "insurance_policy": insurance_policy_items,
                "protection_options": [
                    {"code": "basic", "name": "Proteção básica", "description": "Cobertura obrigatória contra colisão, roubo, furto e eventos naturais conforme a política.", "price_per_day": 0, "mandatory": True},
                    {"code": "intermediate", "name": "Proteção intermediária", "description": "Inclui vidros, assistência ampliada e cobertura de terceiros.", "price_per_day": 35, "mandatory": False},
                    {"code": "premium", "name": "Proteção premium", "description": "Cobertura ampliada, carro reserva e assistência completa conforme a política.", "price_per_day": 60, "mandatory": False},
                ],
            }),
        )
        db.add(rental_company)
        await db.flush()
        insurance_pdf_name = f"{rental_company.id}-insurance-policy.pdf"
        insurance_pdf_path = Path(os.getenv("RENTAL_DOCUMENTS_DIR", "/app/storage/rental_documents")) / insurance_pdf_name
        _write_seed_pdf(insurance_pdf_path, "Política de proteção - BP Empreendimentos", insurance_policy_items)
        rental_company.terms_file_url = f"/rentals/companies/{rental_company.id}/terms/{insurance_pdf_name}"
        rental_settings = json.loads(rental_company.settings_json or "{}")
        rental_settings["insurance_policy_pdf_url"] = rental_company.terms_file_url
        rental_company.settings_json = json.dumps(rental_settings)
        await db.flush()
        # Perfil específico da locadora. Os anexos e a captura ao vivo não são
        # simulados no seed: devem ser registrados pelo fluxo operacional para
        # validar permissões, armazenamento e consentimento em homologação.
        db.add(
            RentalCustomerProfile(
                tenant_id=rental_tenant.id,
                user_id=customer.id,
                cnh_number="01234567890",
                face_capture_purpose="Aguardando captura ao vivo durante o teste de locação.",
            )
        )
        rental_groups = [
            RentalVehicleGroup(company_id=rental_company.id, name='Econômico', code='ECON', vehicle_type='car', description='Carros compactos para deslocamentos urbanos.', suggested_price_per_day=300, is_default=True),
            RentalVehicleGroup(company_id=rental_company.id, name='Conforto', code='CONF', vehicle_type='car', description='Carros confortáveis para viagens e deslocamentos longos.', suggested_price_per_day=350, is_default=True),
            RentalVehicleGroup(company_id=rental_company.id, name='Utilitário', code='UTIL', vehicle_type='pickup', description='Picape para cargas e viagens com mais espaço.', suggested_price_per_day=400, is_default=True),
            RentalVehicleGroup(company_id=rental_company.id, name='Duas rodas', code='MOTO', vehicle_type='motorcycle', description='Motocicletas para mobilidade ágil.', suggested_price_per_day=200, is_default=True),
        ]
        db.add_all(rental_groups)
        await db.flush()
        rental_vehicles = [
            RentalVehicle(company_id=rental_company.id, group_id=rental_groups[0].id, vehicle_type="car", brand="Fiat", model="Palio", year=2015, manufacture_year=2015, plate="BPE1A15", price_per_day=300, status="available", vehicle_condition="used", current_odometer=68000, last_service_odometer=64000, photo_urls=["https://images.unsplash.com/photo-1549317661-bd32c8ce0db2?w=1200"], specifications={"seats": 5, "air_conditioning": True, "transmission": "manual", "power_steering": True}),
            RentalVehicle(company_id=rental_company.id, group_id=rental_groups[1].id, vehicle_type="car", brand="Volkswagen", model="Polo Track", year=2024, manufacture_year=2024, plate="BPE2B24", price_per_day=350, status="available", vehicle_condition="used", current_odometer=18000, last_service_odometer=15000, photo_urls=["https://images.unsplash.com/photo-1503376780353-7e6692767b70?w=1200"], specifications={"seats": 5, "air_conditioning": True, "transmission": "manual", "power_steering": True}),
            RentalVehicle(company_id=rental_company.id, group_id=rental_groups[1].id, vehicle_type="car", brand="Volkswagen", model="Polo Comfortline Automático", year=2020, manufacture_year=2020, plate="BPE3C20", price_per_day=430, status="available", vehicle_condition="used", current_odometer=42000, last_service_odometer=40000, photo_urls=["https://images.unsplash.com/photo-1542362567-b07e54358753?w=1200"], specifications={"seats": 5, "air_conditioning": True, "transmission": "automatic", "power_steering": True}),
            RentalVehicle(company_id=rental_company.id, group_id=rental_groups[2].id, vehicle_type="pickup", brand="Fiat", model="Strada Freedom", year=2024, manufacture_year=2024, plate="BPE4D24", price_per_day=400, status="available", vehicle_condition="used", current_odometer=12000, last_service_odometer=10000, photo_urls=["https://images.unsplash.com/photo-1559416523-140ddc3d238c?w=1200"], specifications={"seats": 5, "air_conditioning": True, "transmission": "manual", "cargo_vehicle": True}),
            RentalVehicle(company_id=rental_company.id, group_id=rental_groups[3].id, vehicle_type="motorcycle", brand="Yamaha", model="Fazer 150", year=2024, manufacture_year=2024, plate="BPE5E24", price_per_day=200, status="available", vehicle_condition="used", current_odometer=9000, last_service_odometer=7000, photo_urls=["https://images.unsplash.com/photo-1558981806-ec527fa84c39?w=1200"], specifications={"seats": 2, "helmet_included": True}),
            RentalVehicle(company_id=rental_company.id, group_id=rental_groups[3].id, vehicle_type="motorcycle", brand="Yamaha", model="Factor 150", year=2024, manufacture_year=2024, plate="BPE6F24", price_per_day=200, status="available", vehicle_condition="used", current_odometer=11000, last_service_odometer=9000, photo_urls=["https://images.unsplash.com/photo-1558980664-10ea7d8f4f16?w=1200"], specifications={"seats": 2, "helmet_included": True}),
            RentalVehicle(company_id=rental_company.id, group_id=rental_groups[3].id, vehicle_type="motorcycle", brand="Honda", model="Start 150", year=2024, manufacture_year=2024, plate="BPE7G24", price_per_day=200, status="available", vehicle_condition="new", current_odometer=0, last_service_odometer=0, photo_urls=["https://images.unsplash.com/photo-1568772585407-9361f9bf3a87?w=1200"], specifications={"seats": 2, "helmet_included": True}),
        ]
        db.add_all(rental_vehicles)
        await db.flush()
        db.add(RentalMaintenance(
            vehicle_id=rental_vehicles[0].id,
            maintenance_type="Troca de óleo",
            description="Intervalo padrão de fábrica para homologação.",
            performed_at=datetime.now(ZoneInfo("America/Sao_Paulo")),
            odometer=0,
            interval_km=10000,
            next_due_odometer=10000,
            cost=280,
            parts=["Óleo do motor", "Filtro de óleo"],
            status="completed",
        ))
        db.add_all([
            RentalPlan(company_id=rental_company.id, group_id=rental_groups[0].id, name="Diária econômica", description="Diária de 24 horas para Palio.", vehicle_type="car", price_per_day=300, price_per_week=1800, price_per_month=5400, deposit_amount=1000, mileage_limit_per_day=300, included_items=["Proteção básica"], reservation_fee_mode="percentage", reservation_fee_value=50, reservation_fee_percent=50, protection_options=[{"code":"basic","name":"Proteção básica","description":"Cobertura obrigatória","price_per_day":0,"mandatory":True},{"code":"intermediate","name":"Proteção intermediária","description":"Vidros, terceiros e assistência ampliada","price_per_day":35},{"code":"premium","name":"Proteção premium","description":"Cobertura ampliada e assistência completa","price_per_day":60}]),
            RentalPlan(company_id=rental_company.id, group_id=rental_groups[1].id, name="Conforto", description="Polo Track e Polo Comfortline Automático.", vehicle_type="car", price_per_day=350, price_per_week=2100, price_per_month=6300, deposit_amount=1000, mileage_limit_per_day=300, included_items=["Proteção básica"], reservation_fee_mode="percentage", reservation_fee_value=50, reservation_fee_percent=50, protection_options=[{"code":"basic","name":"Proteção básica","description":"Cobertura obrigatória","price_per_day":0,"mandatory":True},{"code":"intermediate","name":"Proteção intermediária","description":"Vidros, terceiros e assistência ampliada","price_per_day":35},{"code":"premium","name":"Proteção premium","description":"Cobertura ampliada e assistência completa","price_per_day":60}]),
            RentalPlan(company_id=rental_company.id, group_id=rental_groups[2].id, name="Utilitário", description="Strada Freedom para viagens e cargas.", vehicle_type="pickup", price_per_day=400, price_per_week=2400, price_per_month=7200, deposit_amount=1000, mileage_limit_per_day=300, included_items=["Proteção básica"], reservation_fee_mode="percentage", reservation_fee_value=50, reservation_fee_percent=50, protection_options=[{"code":"basic","name":"Proteção básica","description":"Cobertura obrigatória","price_per_day":0,"mandatory":True},{"code":"intermediate","name":"Proteção intermediária","description":"Vidros, terceiros e assistência ampliada","price_per_day":35},{"code":"premium","name":"Proteção premium","description":"Cobertura ampliada e assistência completa","price_per_day":60}]),
            RentalPlan(company_id=rental_company.id, group_id=rental_groups[3].id, name="Duas rodas", description="Fazer 150, Factor 150 e Start 150. Mínimo de 2 diárias.", vehicle_type="motorcycle", price_per_day=200, price_per_week=400, price_per_month=1300, deposit_amount=500, mileage_limit_per_day=300, included_items=["Capacete"], reservation_fee_mode="percentage", reservation_fee_value=50, reservation_fee_percent=50, protection_options=[{"code":"basic","name":"Proteção básica","description":"Cobertura obrigatória","price_per_day":0,"mandatory":True},{"code":"intermediate","name":"Proteção intermediária","description":"Assistência ampliada","price_per_day":25},{"code":"premium","name":"Proteção premium","description":"Cobertura completa","price_per_day":45}]),
        ])

        # A mesma conta também possui um serviço de locação, demonstrando a
        # relação matriz/filial sem misturar o inventário do estacionamento.
        hybrid_rental = RentalCompany(
            tenant_id=hybrid_tenant.id,
            parent_unit_id=hybrid_parking.id,
            parent_service_type="parking",
            parent_parking_id=hybrid_parking.id,
            name="ServiceHub Mobilidade Locadora",
            service_type="vehicle_rental",
            unit_kind="branch",
            address="R. Des. Amâncio de Souza, 709 - Valença - BA, 45400-000",
            city="Valença",
            latitude=-13.359665,
            longitude=-39.066831,
            cnpj=hybrid_tenant.cnpj,
            is_active=False,
            settings_json=json.dumps({
                "reservation_approval_mode": "manual",
                "reservation_fee_mode": "fixed",
                "reservation_fee_value": 120,
                "refund_deadline_hours": 72,
                "after_deadline_policy": "credit_70",
            }),
        )
        db.add(hybrid_rental)
        await db.flush()
        hybrid_groups = [
            RentalVehicleGroup(company_id=hybrid_rental.id, name="Compacto", code="COMPACT", vehicle_type="car", description="Carros econômicos para deslocamentos urbanos.", suggested_price_per_day=149, is_default=True),
            RentalVehicleGroup(company_id=hybrid_rental.id, name="Duas rodas", code="MOTO", vehicle_type="motorcycle", description="Motocicletas para mobilidade ágil.", suggested_price_per_day=79, is_default=True),
        ]
        db.add_all(hybrid_groups)
        await db.flush()
        db.add_all([
            RentalVehicle(company_id=hybrid_rental.id, group_id=hybrid_groups[0].id, vehicle_type="car", brand="Renault", model="Kwid", year=2025, plate="HBR1A25", price_per_day=149, status="available"),
            RentalVehicle(company_id=hybrid_rental.id, group_id=hybrid_groups[1].id, vehicle_type="motorcycle", brand="Honda", model="CG 160", year=2025, plate="HBR2B25", price_per_day=79, status="available"),
        ])
        db.add_all([
            RentalPlan(company_id=hybrid_rental.id, group_id=hybrid_groups[0].id, name="Diária compacto", description="Plano diário para carro compacto.", vehicle_type="car", price_per_day=149, price_per_week=920, price_per_month=2900, deposit_amount=450, mileage_limit_per_day=200, included_items=["Proteção básica"]),
            RentalPlan(company_id=hybrid_rental.id, group_id=hybrid_groups[1].id, name="Diária motocicleta", description="Plano diário para motocicleta.", vehicle_type="motorcycle", price_per_day=79, price_per_week=490, price_per_month=1600, deposit_amount=250, mileage_limit_per_day=180, included_items=["Capacete"]),
        ])

        # Afiliados independentes para validar indicação e comissão turística.
        # Não recebem reservas prontas: o cenário deve ser criado manualmente.
        guide_tenants = [
            Tenant(name="Guia Valença Histórico", cnpj="33333444000155", email="guia1@servicehub.test", plan=PlanEnum.FREE, status=TenantStatusEnum.ACTIVE),
            Tenant(name="Guia Costa do Dendê", cnpj="33333444000156", email="guia2@servicehub.test", plan=PlanEnum.FREE, status=TenantStatusEnum.ACTIVE),
            Tenant(name="Guia Ilhas da Bahia", cnpj="33333444000157", email="guia3@servicehub.test", plan=PlanEnum.FREE, status=TenantStatusEnum.ACTIVE),
        ]
        db.add_all(guide_tenants)
        await db.flush()
        guide_users = []
        for index, guide_tenant in enumerate(guide_tenants, start=1):
            db.add(PartnerProfile(
                tenant_id=guide_tenant.id,
                service_type="tour_guide",
                company_name=guide_tenant.name,
                cnpj=guide_tenant.cnpj,
                document_type="cnpj",
                document_number=guide_tenant.cnpj,
                registration_status="active",
                responsible_name=f"Guia Turístico {index}",
                city="Valença",
                latitude=-13.3703 + (index * 0.001),
                longitude=-39.0731 + (index * 0.001),
                affiliate_code=f"GT-VAL-{index:03d}",
                approval_status="approved",
            ))
            guide_users.append(User(
                tenant_id=guide_tenant.id,
                name=f"Guia Turístico {index}",
                firt_name="Guia",
                email=f"guia{index}@servicehub.test",
                password_hash=hash_password("123456"),
                phone=f"7597777000{index}",
                cpf=f"9000000000{index:02d}",
                phone_verified=True,
                email_verified=True,
                role=UserRoleEnum.TOUR_GUIDE,
            ))
        db.add_all(guide_users)
        await db.flush()
        parking.accepts_guide_affiliates = True
        parking.guide_commission_terms = json.dumps({
            "daily": {"type": "percentage", "value": 8},
            "weekly": {"type": "percentage", "value": 10},
            "monthly": {"type": "fixed", "value": 80},
        })
        for guide in guide_users:
            db.add(GuideParkingLink(
                guide_user_id=guide.id,
                parking_id=parking.id,
                status="approved",
                commission_type="percentage",
                commission_value="8",
                commission_terms=parking.guide_commission_terms,
            ))
            db.add(GuideService(
                guide_user_id=guide.id,
                name="Passeio histórico por Valença",
                description="Roteiro guiado pelo centro histórico e pontos culturais.",
                price=120,
                duration_minutes="120",
                schedule="08:00-18:00",
                is_active=True,
            ))

        # Afiliados são perfis próprios, separados dos guias turísticos. Eles
        # divulgam os parceiros aprovados, mas não operam passeios próprios.
        affiliate_tenants = [
            Tenant(name="Afiliado Costa do Dendê", cnpj="44444555000161", email="afiliado1@servicehub.test", plan=PlanEnum.FREE, status=TenantStatusEnum.ACTIVE),
            Tenant(name="Afiliado Experiências BA", cnpj="44444555000162", email="afiliado2@servicehub.test", plan=PlanEnum.FREE, status=TenantStatusEnum.ACTIVE),
            Tenant(name="Afiliado Roteiros do Brasil", cnpj="44444555000163", email="afiliado3@servicehub.test", plan=PlanEnum.FREE, status=TenantStatusEnum.ACTIVE),
        ]
        db.add_all(affiliate_tenants)
        await db.flush()
        affiliate_users = []
        for index, affiliate_tenant in enumerate(affiliate_tenants, start=1):
            code = f"AF-VAL-{index:03d}"
            db.add(PartnerProfile(
                tenant_id=affiliate_tenant.id,
                service_type="affiliate",
                company_name=affiliate_tenant.name,
                cnpj=affiliate_tenant.cnpj,
                document_type="cnpj",
                document_number=affiliate_tenant.cnpj,
                registration_status="active",
                responsible_name=f"Afiliado ServiceHub {index}",
                city="Valença",
                latitude=-13.361 + (index * 0.001),
                longitude=-39.068 + (index * 0.001),
                affiliate_code=code,
                instagram=f"@servicehub.afiliado{index}",
                approval_status="approved",
            ))
            affiliate_users.append(User(
                tenant_id=affiliate_tenant.id,
                name=f"Afiliado ServiceHub {index}",
                firt_name="Afiliado",
                email=f"afiliado{index}@servicehub.test",
                password_hash=hash_password("123456"),
                phone=f"7596666000{index}",
                cpf=f"8000000000{index:02d}",
                phone_verified=True,
                email_verified=True,
                # Affiliate is a partner manager for authentication, but its
                # PartnerProfile service type drives a separate, non-guide UI.
                role=UserRoleEnum.PARTNER_MANAGER,
                requires_shift=False,
            ))
        db.add_all(affiliate_users)
        await db.flush()
        # Each affiliate begins with services explicitly approved by their
        # partners. The generic link avoids treating a referral as a parking
        # or guide-only relationship.
        for affiliate in affiliate_users:
            db.add_all([
                AffiliateServiceLink(
                    affiliate_user_id=affiliate.id,
                    partner_tenant_id=tourism_tenant.id,
                    service_type="tourism_company",
                    service_unit_id=tourism_unit.id,
                    status="approved",
                    commission_type="percentage",
                    commission_value="10",
                    public_slug=f"passeios-valenca-{affiliate.id[:6]}",
                ),
                AffiliateServiceLink(
                    affiliate_user_id=affiliate.id,
                    partner_tenant_id=tenant.id,
                    service_type="parking",
                    service_unit_id=parking.id,
                    status="approved",
                    commission_type="percentage",
                    commission_value="8",
                    public_slug=f"estacionamento-valenca-{affiliate.id[:6]}",
                ),
                AffiliateServiceLink(
                    affiliate_user_id=affiliate.id,
                    partner_tenant_id=rental_tenant.id,
                    service_type="vehicle_rental",
                    service_unit_id=rental_company.id,
                    status="approved",
                    commission_type="percentage",
                    commission_value="6",
                    public_slug=f"locadora-valenca-{affiliate.id[:6]}",
                ),
            ])
        for operator in operators:
            db.add(OperatorParkingAssignment(operator_id=operator.id, parking_id=parking.id))
            db.add(OperatorWorkProfile(operator_id=operator.id, parking_id=parking.id,
                                       daily_hours=8, lunch_minutes=60,
                                       work_modality="24h", days_off="[]", bank_hours=0))
        # Shift times are stored as Brazil wall-clock values.  Start the
        # homologation schedule on today's local date so an operator can open
        # a turn immediately after a seed reset (UTC can already be tomorrow
        # or still be yesterday for Valença/Bahia).
        now = datetime.now(ZoneInfo("America/Sao_Paulo")).replace(
            hour=0, minute=0, second=0, microsecond=0, tzinfo=None
        )
        for offset in range(7):
            day = now + timedelta(days=offset)
            for index, operator in enumerate(operators):
                start = day + timedelta(hours=index * 8)
                end = start + timedelta(hours=8)
                db.add(OperatorWorkShift(operator_id=operator.id, parking_id=parking.id,
                                         starts_at=start, ends_at=end))

        # Cada parceiro de serviço começa com dois operadores. A conta
        # híbrida possui os mesmos operadores autorizados na matriz de
        # estacionamento e na filial de locação.
        for operator in rental_operators:
            # Keep the generic assignment alongside the schedule. This is the
            # authorization used when the manager marks an operator as not
            # requiring a shift, and prevents the drawer/API from diverging.
            db.add(OperatorServiceAssignment(
                operator_id=operator.id,
                service_type="vehicle_rental",
                service_unit_id=rental_company.id,
            ))
            for offset in range(7):
                day = now + timedelta(days=offset)
                db.add(OperatorWorkShift(
                    operator_id=operator.id, rental_company_id=rental_company.id,
                    service_type="vehicle_rental",
                    starts_at=day + timedelta(hours=7),
                    ends_at=day + timedelta(hours=15),
                ))
        for operator in hybrid_operators:
            db.add(OperatorParkingAssignment(operator_id=operator.id, parking_id=hybrid_parking.id))
            db.add(OperatorWorkProfile(operator_id=operator.id, parking_id=hybrid_parking.id,
                                       daily_hours=8, lunch_minutes=60,
                                       work_modality="commercial", days_off="[]", bank_hours=0))
            db.add(OperatorServiceAssignment(
                operator_id=operator.id,
                service_type="vehicle_rental",
                service_unit_id=hybrid_rental.id,
            ))
            for offset in range(7):
                day = now + timedelta(days=offset)
                db.add(OperatorWorkShift(
                    operator_id=operator.id, parking_id=hybrid_parking.id,
                    starts_at=day + timedelta(hours=7), ends_at=day + timedelta(hours=15),
                ))
                db.add(OperatorWorkShift(
                    operator_id=operator.id, rental_company_id=hybrid_rental.id,
                    service_type="vehicle_rental",
                    starts_at=day + timedelta(hours=15), ends_at=day + timedelta(hours=23),
                ))

        # Turno mínimo da unidade de Cotia para validar escopo de operador.
        db.add(OperatorParkingAssignment(operator_id=cotia_operator.id, parking_id=cotia_parking.id))
        db.add(OperatorWorkProfile(operator_id=cotia_operator.id, parking_id=cotia_parking.id,
                                   daily_hours=8, lunch_minutes=60,
                                   work_modality="commercial", days_off="[]", bank_hours=0))
        cotia_day = now
        db.add(OperatorWorkShift(operator_id=cotia_operator.id, parking_id=cotia_parking.id,
                                 starts_at=cotia_day + timedelta(hours=6),
                                 ends_at=cotia_day + timedelta(hours=14)))
        db.add(OperatorParkingAssignment(operator_id=cotia_operator_2.id, parking_id=cotia_parking.id))
        db.add(OperatorWorkProfile(operator_id=cotia_operator_2.id, parking_id=cotia_parking.id,
                                   daily_hours=8, lunch_minutes=60, work_modality="commercial",
                                   days_off="[]", bank_hours=0))
        db.add(OperatorWorkShift(operator_id=cotia_operator_2.id, parking_id=cotia_parking.id,
                                 starts_at=cotia_day + timedelta(hours=14),
                                 ends_at=cotia_day + timedelta(hours=22)))

        db.add(Vehicle(id=SEED_VEHICLE_ID, user_id=customer.id, nickname="Meu carro",
                       plate="PKH1A23", brand="Toyota", model="Corolla", color="Prata",
                       vehicle_document="CRLV-2026-TESTE", ownership_type="owner",
                       is_active=True, vehicle_type="car"))
        db.add(WalletPaymentMethod(user_id=customer.id, method_type="card",
                                  label="Cartão de teste", last_four="4242",
                                  card_brand="Visa", cardholder_name="Cliente de Homologação",
                                  expiration_month=12, expiration_year=2030, is_active=True))
        customer_assets = [
            (customers[0], "Cliente Dois", "QWE2A26", "Honda", "CG 160", "Preta", "1111"),
            (customers[1], "Cliente Três", "RTY3B26", "Toyota", "Yaris", "Branco", "2222"),
        ]
        for user, holder, plate, brand, model, color, last_four in customer_assets:
            db.add(Vehicle(user_id=user.id, nickname="Veículo de teste", plate=plate,
                           brand=brand, model=model, color=color,
                           vehicle_document=f"CRLV-{plate}", ownership_type="owner",
                           is_active=True, vehicle_type="motorcycle" if brand == "Honda" else "car"))
            db.add(WalletPaymentMethod(user_id=user.id, method_type="card",
                                      label=f"Cartão {holder}", last_four=last_four,
                                      card_brand="Mastercard", cardholder_name=holder,
                                      expiration_month=10, expiration_year=2031, is_active=True))

        # Conveniência genérica para os serviços que podem vender produtos:
        # locadora e complexo esportivo também têm catálogo próprio, sem
        # reutilizar o estacionamento nem misturar estoque entre tenants.
        rental_category = ParkingConvenienceCategory(
            tenant_id=rental_tenant.id, name="Lanchonete", subcategory="Bebidas"
        )
        sports_category = ParkingConvenienceCategory(
            tenant_id=sports_tenant.id, name="Lanchonete", subcategory="Bebidas"
        )
        db.add_all([rental_category, sports_category])
        await db.flush()
        db.add_all([
            ParkingConvenienceSettings(
                service_type="vehicle_rental", service_unit_id=rental_company.id,
                menu_enabled=True, cover_charge_enabled=False,
                waiter_service_enabled=False, tips_enabled=False,
            ),
            ParkingConvenienceSettings(
                service_type="sports_field", service_unit_id=sports_parking.id,
                menu_enabled=True, cover_charge_enabled=False,
                waiter_service_enabled=False, tips_enabled=False,
            ),
            ParkingConvenienceProduct(
                service_type="vehicle_rental", service_unit_id=rental_company.id,
                category_id=rental_category.id, category="Lanchonete",
                subcategory="Bebidas", name="Água da locadora",
                description="Água mineral para retirada do veículo.",
                price=5.0, barcode="7890000000102", stock_quantity=40,
            ),
            ParkingConvenienceProduct(
                service_type="sports_field", service_unit_id=sports_parking.id,
                category_id=sports_category.id, category="Lanchonete",
                subcategory="Bebidas", name="Isotônico",
                description="Bebida para atletas.", price=9.0,
                barcode="7890000000119", stock_quantity=40,
            ),
        ])
        db.add(PartnerPaymentAccount(
            tenant_id=tenant.id, provider="mercado_pago",
            provider_account_id="mp_test_seller_valenca", account_label="Conta de teste",
            pix_key="teste@parkhere.test", account_holder_name=tenant.name,
            account_holder_document=tenant.cnpj, verification_status="test",
            status="active", is_default=True, is_active=True,
        ))
        for service_type, mode, fixed, percentage in [
            ("parking", "percentage", 0, 1),
            ("additional_services", "percentage", 0, 5),
            ("guide_commission", "percentage", 0, 10),
            # Locação: a taxa do cliente entra no total pago; a taxa do
            # parceiro é retida do repasse, ambas congeladas na reserva.
            ("vehicle_rental_customer", "percentage", 0, 1),
            ("vehicle_rental_partner", "percentage", 0, 3),
            ("tourism_customer", "percentage", 0, 1),
            ("tourism_partner", "percentage", 0, 3),
            ("reservation_customer", "percentage", 0, 1),
            ("reservation_partner", "percentage", 0, 3),
            ("cancellation", "fixed", 5, 0),
            ("module", "percentage", 0, 3),
        ]:
            db.add(PlatformFee(service_type=service_type, fee_mode=mode,
                               fixed_amount=fixed, percentage=percentage,
                               min_fee=0, is_active=True))
        db.add_all([
            PartnerPlatformFee(tenant_id=rental_tenant.id, service_type="vehicle_rental_customer", fee_mode="percentage", percentage=1, fixed_amount=0, min_fee=0, is_active=True),
            PartnerPlatformFee(tenant_id=rental_tenant.id, service_type="vehicle_rental_partner", fee_mode="percentage", percentage=3, fixed_amount=0, min_fee=0, is_active=True),
            PartnerPlatformFee(tenant_id=hybrid_tenant.id, service_type="vehicle_rental_customer", fee_mode="percentage", percentage=1, fixed_amount=0, min_fee=0, is_active=True),
            PartnerPlatformFee(tenant_id=hybrid_tenant.id, service_type="vehicle_rental_partner", fee_mode="percentage", percentage=3, fixed_amount=0, min_fee=0, is_active=True),
            PartnerPlatformFee(tenant_id=tourism_tenant.id, service_type="tourism_customer", fee_mode="percentage", percentage=1, fixed_amount=0, min_fee=0, is_active=True),
            PartnerPlatformFee(tenant_id=tourism_tenant.id, service_type="tourism_partner", fee_mode="percentage", percentage=3, fixed_amount=0, min_fee=0, is_active=True),
        ])
        for feature in ("financial_management", "dashboard", "convenience_management"):
            db.add(PartnerFeatureEntitlement(tenant_id=tenant.id, feature_key=feature,
                                              is_enabled=(feature == "financial_management"),
                                              is_paid=(feature != "financial_management"),
                                              price=49.90 if feature != "dashboard" else 39.90,
                                              billing_period="monthly", billing_prices=json.dumps({"monthly": 49.90}),
                                              notes="Homologação"))
        for feature in ("financial_management", "dashboard"):
            db.add(PartnerFeatureEntitlement(tenant_id=hybrid_tenant.id, feature_key=feature,
                                              is_enabled=(feature == "financial_management"),
                                              is_paid=(feature != "financial_management"),
                                              price=49.90 if feature != "dashboard" else 39.90,
                                              billing_period="monthly", billing_prices=json.dumps({"monthly": 49.90}),
                                              notes="Homologação multi-serviço"))
        for feature, price in (("rental_management", 49.90), ("rental_operations", 69.90)):
            db.add(PartnerFeatureEntitlement(tenant_id=rental_tenant.id, feature_key=feature,
                                              is_enabled=True, is_paid=True, price=price,
                                              billing_period="monthly",
                                              billing_prices=json.dumps({"monthly": price, "annual": price * 10}),
                                              notes="Homologação locação"))
            db.add(PartnerFeatureEntitlement(tenant_id=hybrid_tenant.id, feature_key=feature,
                                              is_enabled=True, is_paid=True, price=price,
                                              billing_period="monthly",
                                              billing_prices=json.dumps({"monthly": price, "annual": price * 10}),
                                              notes="Homologação locação multi-serviço"))
        for feature, price, enabled in (
            ("financial_management", 49.90, True),
            ("dashboard", 39.90, True),
            ("rental_management", 49.90, True),
            ("rental_operations", 69.90, True),
            ("convenience_management", 29.90, False),
        ):
            db.add(PartnerFeatureEntitlement(
                tenant_id=cotia_tenant.id, feature_key=feature,
                is_enabled=enabled, is_paid=not enabled, price=price,
                billing_period="monthly",
                billing_prices=json.dumps({"monthly": price, "annual": price * 10}),
                notes="Homologação Cotia",
            ))
        # No ambiente de homologação todos os parceiros começam com os
        # módulos pagos liberados, para que o QA consiga percorrer o fluxo
        # inteiro sem depender de aprovação manual de entitlement.
        homologation_tenants = [
            tenant.id, rental_tenant.id, hybrid_tenant.id, cotia_tenant.id, sports_tenant.id,
            tourism_tenant.id, tourism_demo_tenant.id, car_wash_tenant.id,
            *(guide_tenant.id for guide_tenant in guide_tenants),
            *(affiliate_tenant.id for affiliate_tenant in affiliate_tenants),
        ]
        for tenant_id in homologation_tenants:
            for feature_key, price in (
                ("financial_management", 49.90),
                ("dashboard", 39.90),
                ("convenience_management", 29.90),
                ("rental_management", 49.90),
                ("rental_operations", 69.90),
                ("parking_management", 0),
                ("parking_operations", 0),
                ("services_management", 0),
                ("team_management", 0),
                ("guide_affiliations", 0),
                ("additional_units", 25),
                ("additional_services", 15),
                ("cash_management_basic", 0),
                ("system_full_access", 230.0),
            ):
                entitlement = await db.scalar(select(PartnerFeatureEntitlement).where(
                    PartnerFeatureEntitlement.tenant_id == tenant_id,
                    PartnerFeatureEntitlement.feature_key == feature_key,
                ))
                if entitlement is None:
                    entitlement = PartnerFeatureEntitlement(
                        tenant_id=tenant_id, feature_key=feature_key, price=price,
                        billing_period="monthly",
                        billing_prices=json.dumps({"monthly": price, "annual": price * 10}),
                        notes="Homologação: funcionalidade liberada",
                    )
                    db.add(entitlement)
                entitlement.is_enabled = True
                entitlement.is_paid = True
            # Perfis padrão por parceiro: toda funcionalidade nova deve nascer
            # com regras explícitas, sem depender de permissões implícitas.
            default_profiles = {
                "Gestor": ["*"],
                "Operador": DEFAULT_OPERATOR_PERMISSIONS,
            }
            for profile_name, permissions in default_profiles.items():
                profile = await db.scalar(select(PartnerPermissionProfile).where(
                    PartnerPermissionProfile.tenant_id == tenant_id,
                    PartnerPermissionProfile.name == profile_name,
                ))
                if profile is None:
                    db.add(PartnerPermissionProfile(
                        tenant_id=tenant_id,
                        scope="partner",
                        name=profile_name,
                        permissions=json.dumps(permissions),
                        is_active=True,
                    ))
        # Financeiro Pro exige uma conta de origem/destino para cada
        # lançamento. As empresas demonstrativas já nascem com Caixa e PIX
        # para que o fluxo manual não pare antes do primeiro lançamento.
        operational_tenants = [
            tenant.id,
            rental_tenant.id,
            hybrid_tenant.id,
            cotia_tenant.id,
            sports_tenant.id,
            tourism_tenant.id,
            car_wash_tenant.id,
        ]
        for tenant_id in operational_tenants:
            for account_name, account_type in (
                ("Caixa principal", "cash"),
                ("Carteira PIX", "pix"),
            ):
                existing_account = await db.scalar(
                    select(FinancialAccount).where(
                        FinancialAccount.tenant_id == tenant_id,
                        FinancialAccount.name == account_name,
                    )
                )
                if existing_account is None:
                    db.add(
                        FinancialAccount(
                            tenant_id=tenant_id,
                            name=account_name,
                            account_type=account_type,
                            opening_balance=0,
                            is_active=True,
                        )
                    )
        for profile_name, permissions in {
            "Administração": ["*"],
            "Gestão do sistema": ["partners.view", "partners.edit", "features.manage", "fees.manage", "audit.view"],
            "Suporte": ["partners.view", "users.view", "audit.view"],
        }.items():
            profile = await db.scalar(select(PartnerPermissionProfile).where(
                PartnerPermissionProfile.tenant_id.is_(None),
                PartnerPermissionProfile.scope == "system",
                PartnerPermissionProfile.name == profile_name,
            ))
            if profile is None:
                db.add(PartnerPermissionProfile(
                    tenant_id=None, scope="system", name=profile_name,
                    permissions=json.dumps(permissions), is_active=True,
                ))
        if include_demo_reservations:
            await _seed_completed_demo_activity(
                db=db,
                parking=parking,
                parking_manager=manager,
                customer=customer,
                tourism_unit=tourism_demo_unit,
                tourism_demo_tenant=tourism_demo_tenant,
                tourism_demo_manager=tourism_demo_manager,
                sports_parking=sports_parking,
                sports_tenant=sports_tenant,
                sports_manager=sports_manager,
                hybrid_tenant=hybrid_tenant,
                hybrid_parking=hybrid_parking,
                hybrid_rental=hybrid_rental,
                hybrid_manager=hybrid_manager,
            )
            demo_message = " com reservas, locações, quadras e vendas de conveniência demonstrativas."
        else:
            demo_message = " sem reservas ou vendas; use o seed demo para popular transações."
        await db.commit()
        print(f"Seed de parceiros criado: catálogo de mobilidade, locação, turismo e quadras.{demo_message}")
        print("Admins: admin@parkhere.test, luisrigaud@gmail.com, rigaudpinheiro@gmail.com, joselitocp@hotmail.com - senha 123456")
        print("Turismo: felipecesarmsp@gmail.com, lolliturismo@gmail.com - senha 123456")
        print("Quadras: ituelitegroup@gmail.com - senha 123456")
        print("Locadora: gestor.locadora@servicehub.test ou bpimports@servicehub.com / senha 123456")
        print("Complexo esportivo: gestor.esportes@servicehub.test / operador.esportes@servicehub.test - senha 123456")
        print("Guias: guia1..3@servicehub.test / senha 123456")
        print("Afiliados: afiliado1..3@servicehub.test / senha 123456")
        print("Turismo: gestor.turismo@servicehub.test / operador.turismo@servicehub.test - senha 123456")
        return

    async with AsyncSessionLocal() as db:
        existing = await db.execute(select(User).where(User.email == "cliente@parkhere.test"))
        if existing.scalar_one_or_none():
            await refresh_existing_seed(db)
            await ensure_system_admin_seed_user(db)
            await ensure_partner_seed_user(db)
            await ensure_guide_partner_seed_user(db)
            await ensure_partner_operator_seed_user(db)
            await cleanup_example_seed_users(db)
            await ensure_descriptive_seed_users(db)
            await ensure_partner_profile(db)
            await ensure_demo_partner_tenants(db)
            await ensure_seed_schedule(db)
            await ensure_platform_fees(db)
            await ensure_partner_payment_accounts(db)
            await ensure_customer_seed_assets(db)
            print("Seed already applied.")
            print("Seed partner, parking management fields, platform fees and payment account refreshed.")
            return

        tenant = Tenant(
            name="ParkHere Valenca Centro",
            cnpj="11222333000144",
            email="operacao@parkhere.test",
            plan=PlanEnum.PRO,
            status=TenantStatusEnum.TRIAL,
        )
        db.add(tenant)
        await db.flush()

        guide_tenant = Tenant(
            name="Guia Turístico ParkHere",
            cnpj="99900000000001",
            email="guia@parkhere.test",
            plan=PlanEnum.FREE,
            status=TenantStatusEnum.TRIAL,
        )
        db.add(guide_tenant)
        await db.flush()

        system_admin = User(
            tenant_id=None,
            name="Admin Master ParkHere",
            firt_name="Admin",
            email="admin@parkhere.test",
            password_hash=hash_password("123456"),
            phone="71999990000",
            phone_verified=True,
            email_verified=True,
            role=UserRoleEnum.SUPER_ADMIN,
        )
        partner_user = User(
            tenant_id=tenant.id,
            name="Parceiro Estacionamento",
            firt_name="Parceiro",
            email="parceiro@parkhere.test",
            password_hash=hash_password("123456"),
            phone="71999991111",
            phone_verified=True,
            email_verified=True,
            role=UserRoleEnum.PARTNER_MANAGER,
        )
        operator_user = User(
            tenant_id=tenant.id,
            name="Operador Estacionamento",
            firt_name="Operador",
            email="operador@parkhere.test",
            password_hash=hash_password("123456"),
            phone="71999993333",
            phone_verified=True,
            email_verified=True,
            role=UserRoleEnum.OPERATOR,
            permissions=json.dumps(DEFAULT_OPERATOR_PERMISSIONS),
        )
        customer = User(
            name="Cliente",
            firt_name="Teste",
            email="cliente@parkhere.test",
            password_hash=hash_password("123456"),
            phone="71988887777",
            phone_verified=True,
            email_verified=True,
            role=UserRoleEnum.CUSTOMER,
        )
        guide_user = User(
            tenant_id=guide_tenant.id,
            name="Guia Turistico ParkHere",
            firt_name="Guia",
            email="guia@parkhere.test",
            password_hash=hash_password("123456"),
            phone="71999992222",
            phone_verified=True,
            email_verified=True,
            role=UserRoleEnum.TOUR_GUIDE,
        )
        db.add_all([system_admin, partner_user, operator_user, customer, guide_user])
        await db.flush()
        await ensure_partner_profile(db, tenant.id, commit=False)
        db.add(PartnerProfile(
            tenant_id=guide_tenant.id,
            service_type="tour_guide",
            company_name="Guia Turístico ParkHere",
            cnpj="99900000000001",
            document_type="cnpj",
            document_number="99900000000001",
            registration_status="active",
            responsible_name="Guia Turístico ParkHere",
            approval_status="approved",
        ))
        await ensure_descriptive_seed_users(db, commit=False)
        demo_tenants = await ensure_demo_partner_tenants(db, commit=False)

        parkings = [
            Parking(
                tenant_id=tenant.id,
                name="Estacionamento Central ParkHere",
                address="Rua Conselheiro Ferraz, Centro, Valenca - BA",
                city="Valenca",
                lat=-13.3703,
                lng=-39.0731,
                rating=4.9,
                total_spots=60,
                available_spots=18,
                covered_spots=24,
                uncovered_spots=36,
                vip_spots=3,
                large_spots=4,
                bus_spots=1,
                pickup_spots=4,
                first_hour_price=10,
                additional_hour_price=5,
                daily_price=40,
                weekly_price=180,
                monthly_price=300,
                covered_first_hour_price=14,
                covered_additional_hour_price=7,
                covered_daily_price=52,
                covered_weekly_price=230,
                covered_monthly_price=380,
                uncovered_first_hour_price=10,
                uncovered_additional_hour_price=5,
                uncovered_daily_price=40,
                uncovered_weekly_price=180,
                uncovered_monthly_price=300,
                has_covered_area=True,
                has_vip_spots=True,
                has_24h_gate=True,
                work_regime="three_shifts",
                has_security_system=True,
                wants_automatic_access=True,
                has_automatic_access=False,
            ),
            Parking(
                id="f2870de7-2129-49d4-8d3a-9fc990010e21",
                tenant_id=demo_tenants["pelourinho"].id,
                name="ParkHere Valenca VIP",
                address="Av. ACM, Centro, Valenca - BA",
                city="Valenca",
                lat=-13.3668,
                lng=-39.0705,
                rating=4.7,
                total_spots=35,
                available_spots=7,
                covered_spots=20,
                uncovered_spots=15,
                vip_spots=4,
                large_spots=2,
                bus_spots=0,
                pickup_spots=3,
                first_hour_price=18,
                additional_hour_price=9,
                daily_price=75,
                weekly_price=330,
                monthly_price=560,
                covered_first_hour_price=22,
                covered_additional_hour_price=11,
                covered_daily_price=90,
                covered_weekly_price=390,
                covered_monthly_price=680,
                uncovered_first_hour_price=18,
                uncovered_additional_hour_price=9,
                uncovered_daily_price=75,
                uncovered_weekly_price=330,
                uncovered_monthly_price=560,
                has_covered_area=True,
                has_vip_spots=True,
                has_24h_gate=True,
                work_regime="three_shifts",
                has_security_system=True,
                wants_automatic_access=True,
                has_automatic_access=False,
            ),
            Parking(
                tenant_id=demo_tenants["comercio"].id,
                name="ParkHere Valenca Comercio Express",
                address="Rua Governador Goncalves, Valenca - BA",
                city="Valenca",
                lat=-13.3727,
                lng=-39.0762,
                rating=4.4,
                total_spots=42,
                available_spots=11,
                covered_spots=0,
                uncovered_spots=42,
                vip_spots=0,
                large_spots=3,
                bus_spots=0,
                pickup_spots=2,
                first_hour_price=8,
                additional_hour_price=4,
                daily_price=32,
                weekly_price=150,
                monthly_price=240,
                covered_first_hour_price=0,
                covered_additional_hour_price=0,
                covered_daily_price=0,
                covered_weekly_price=0,
                covered_monthly_price=0,
                uncovered_first_hour_price=8,
                uncovered_additional_hour_price=4,
                uncovered_daily_price=32,
                uncovered_weekly_price=150,
                uncovered_monthly_price=240,
                has_covered_area=False,
                has_vip_spots=False,
                has_24h_gate=False,
                has_security_system=True,
                wants_automatic_access=False,
                has_automatic_access=False,
            ),
            Parking(
                tenant_id=demo_tenants["salvador"].id,
                name="ParkHere Salvador Barra",
                address="Av. Oceanica, Barra, Salvador - BA",
                city="Salvador",
                lat=-13.0091,
                lng=-38.5327,
                rating=4.6,
                total_spots=55,
                available_spots=16,
                covered_spots=20,
                uncovered_spots=35,
                vip_spots=2,
                large_spots=4,
                bus_spots=1,
                pickup_spots=3,
                first_hour_price=14,
                additional_hour_price=7,
                daily_price=58,
                weekly_price=260,
                monthly_price=440,
                covered_first_hour_price=18,
                covered_additional_hour_price=9,
                covered_daily_price=72,
                covered_weekly_price=320,
                covered_monthly_price=540,
                uncovered_first_hour_price=14,
                uncovered_additional_hour_price=7,
                uncovered_daily_price=58,
                uncovered_weekly_price=260,
                uncovered_monthly_price=440,
                has_covered_area=True,
                has_vip_spots=True,
                has_24h_gate=True,
                work_regime="three_shifts",
                has_security_system=True,
                wants_automatic_access=False,
                has_automatic_access=False,
            ),
            Parking(
                tenant_id=demo_tenants["sao_paulo"].id,
                name="ParkHere Sao Paulo Paulista",
                address="Av. Paulista, Bela Vista, Sao Paulo - SP",
                city="Sao Paulo",
                lat=-23.5614,
                lng=-46.6559,
                rating=4.8,
                total_spots=120,
                available_spots=34,
                covered_spots=80,
                uncovered_spots=40,
                vip_spots=8,
                large_spots=10,
                bus_spots=3,
                pickup_spots=8,
                first_hour_price=22,
                additional_hour_price=12,
                daily_price=95,
                weekly_price=430,
                monthly_price=760,
                covered_first_hour_price=28,
                covered_additional_hour_price=14,
                covered_daily_price=115,
                covered_weekly_price=520,
                covered_monthly_price=920,
                uncovered_first_hour_price=22,
                uncovered_additional_hour_price=12,
                uncovered_daily_price=95,
                uncovered_weekly_price=430,
                uncovered_monthly_price=760,
                has_covered_area=True,
                has_vip_spots=True,
                has_24h_gate=True,
                work_regime="three_shifts",
                has_security_system=True,
                wants_automatic_access=True,
                has_automatic_access=False,
            ),
            Parking(
                tenant_id=demo_tenants["curitiba"].id,
                name="ParkHere Curitiba Batel",
                address="Av. do Batel, Batel, Curitiba - PR",
                city="Curitiba",
                lat=-25.4421,
                lng=-49.2876,
                rating=4.7,
                total_spots=70,
                available_spots=22,
                covered_spots=45,
                uncovered_spots=25,
                vip_spots=3,
                large_spots=5,
                bus_spots=1,
                pickup_spots=4,
                first_hour_price=16,
                additional_hour_price=8,
                daily_price=65,
                weekly_price=290,
                monthly_price=510,
                covered_first_hour_price=20,
                covered_additional_hour_price=10,
                covered_daily_price=78,
                covered_weekly_price=350,
                covered_monthly_price=620,
                uncovered_first_hour_price=16,
                uncovered_additional_hour_price=8,
                uncovered_daily_price=65,
                uncovered_weekly_price=290,
                uncovered_monthly_price=510,
                has_covered_area=True,
                has_vip_spots=False,
                has_24h_gate=True,
                work_regime="three_shifts",
                has_security_system=True,
                wants_automatic_access=False,
                has_automatic_access=False,
            ),
            Parking(
                id="786b3012-1773-445b-807b-5d1b18d2efef",
                tenant_id=demo_tenants["pelourinho"].id,
                name="ESTACIONAMENTO TESTE",
                address="Rua Conselheiro Ferraz, Centro, Valença - BA",
                city="Valenca",
                lat=-13.3597,
                lng=-39.0669,
                rating=4.5,
                total_spots=24,
                available_spots=18,
                covered_spots=10,
                uncovered_spots=14,
                vip_spots=2,
                large_spots=2,
                bus_spots=0,
                pickup_spots=2,
                first_hour_price=10,
                additional_hour_price=5,
                daily_price=40,
                weekly_price=180,
                monthly_price=300,
                covered_first_hour_price=14,
                covered_additional_hour_price=7,
                covered_daily_price=52,
                covered_weekly_price=230,
                covered_monthly_price=380,
                uncovered_first_hour_price=10,
                uncovered_additional_hour_price=5,
                uncovered_daily_price=40,
                uncovered_weekly_price=180,
                uncovered_monthly_price=300,
                has_covered_area=True,
                has_vip_spots=True,
                has_24h_gate=False,
                has_security_system=True,
                operating_hours=json.dumps({
                    "mon": {"open": "07:00", "close": "18:00"},
                    "tue": {"open": "07:00", "close": "18:00"},
                    "wed": {"open": "07:00", "close": "18:00"},
                    "thu": {"open": "07:00", "close": "18:00"},
                    "fri": {"open": "07:00", "close": "18:00"},
                    "sat": {"open": "08:00", "close": "13:00"},
                }),
                category_pricing=json.dumps({
                    "uncovered": {"first_hour_price": 10, "additional_hour_price": 5, "daily_price": 40, "weekly_price": 180, "monthly_price": 300},
                    "covered": {"first_hour_price": 14, "additional_hour_price": 7, "daily_price": 52, "weekly_price": 230, "monthly_price": 380},
                    "vip": {"first_hour_price": 22, "additional_hour_price": 11, "daily_price": 90, "weekly_price": 390, "monthly_price": 680},
                    "large": {"first_hour_price": 18, "additional_hour_price": 9, "daily_price": 75, "weekly_price": 330, "monthly_price": 560},
                }),
            ),
        ]
        db.add_all(parkings)
        await db.flush()
        parkings[0].guide_commission_terms = json.dumps({
            "daily": {"commission_type": "fixed", "commission_value": 8},
            "weekly": {"commission_type": "percentage", "commission_value": 12},
            "monthly": {"commission_type": "percentage", "commission_value": 15},
            "long_term": {"commission_type": "percentage", "commission_value": 18},
        })
        parkings[0].accepts_guide_affiliates = True

        db.add(
            GuideParkingLink(
                guide_user_id=guide_user.id,
                parking_id=parkings[0].id,
                status="approved",
                commission_type="percentage",
                commission_value="10",
                commission_terms=json.dumps({
                    "daily": {"commission_type": "fixed", "commission_value": 8},
                    "weekly": {"commission_type": "percentage", "commission_value": 12},
                    "monthly": {"commission_type": "percentage", "commission_value": 15},
                    "long_term": {"commission_type": "percentage", "commission_value": 18},
                }),
            )
        )
        db.add(
            GuideService(
                guide_user_id=guide_user.id,
                name="Roteiro histórico de Valença",
                description="Passeio guiado pelo centro histórico.",
                price=120,
                duration_minutes="120",
                is_active=True,
            )
        )

        db.add_all(
            [
                ParkingService(parking_id=parkings[0].id, code="car_wash", name="Lava-jato", price=30),
                ParkingService(parking_id=parkings[0].id, code="tour_guide", name="Guia turistico", price=50),
                ParkingService(parking_id=parkings[1].id, code="car_wash", name="Lava-jato premium", price=50),
                ParkingService(parking_id=parkings[1].id, code="tour_guide", name="Guia turistico", price=100),
                ParkingService(parking_id=parkings[1].id, code="transport", name="Transporte", price=50),
                ParkingService(parking_id=parkings[2].id, code="transport", name="Transporte rapido", price=25),
                ParkingService(parking_id=parkings[3].id, code="car_wash", name="Lavagem express", price=40),
                ParkingService(parking_id=parkings[3].id, code="tour_guide", name="Guia Barra", price=80),
                ParkingService(parking_id=parkings[4].id, code="car_wash", name="Lavagem premium", price=65),
                ParkingService(parking_id=parkings[4].id, code="transport", name="Transfer urbano", price=45),
                ParkingService(parking_id=parkings[5].id, code="car_wash", name="Lavagem ecológica", price=48),
                ParkingService(parking_id=parkings[5].id, code="transport", name="Transporte executivo", price=55),
                ParkingService(parking_id=parkings[6].id, code="car_wash", name="Lavagem teste", price=30),
                ParkingService(parking_id=parkings[6].id, code="tour_guide", name="Passeio guiado de teste", price=50),
            ]
        )

        vehicle = Vehicle(
            id=SEED_VEHICLE_ID,
            user_id=customer.id,
            nickname="Meu carro",
            plate="PKH1A23",
            brand="Toyota",
            model="Corolla",
            color="Prata",
            vehicle_document="CRLV-2026-TESTE",
            ownership_type="owner",
            is_active=True,
        )
        db.add(vehicle)
        await db.flush()

        db.add_all(
            [
                DriverDocument(
                    user_id=customer.id,
                    document_type="CNH",
                    document_number="CNH123456789",
                    is_verified=True,
                ),
                WalletPaymentMethod(
                    user_id=customer.id,
                    method_type="credit_card",
                    label="Visa final 4242",
                    last_four="4242",
                    card_brand="Visa",
                    cardholder_name="Cliente Teste",
                    expiration_month=12,
                    expiration_year=2030,
                    is_active=True,
                ),
            ]
        )

        await ensure_platform_fees(db, commit=False)
        await ensure_partner_payment_accounts(db, tenant_id=tenant.id, commit=False)
        await ensure_seed_schedule(db, commit=False)

        await db.commit()

        # Refresh the same complete non-transactional scenario on a clean DB.
        await refresh_existing_seed(db)
        await ensure_system_admin_seed_user(db)
        await ensure_partner_seed_user(db)
        await ensure_guide_partner_seed_user(db)
        await ensure_partner_operator_seed_user(db)
        await cleanup_example_seed_users(db)
        await ensure_descriptive_seed_users(db)
        await ensure_partner_profile(db)
        await ensure_demo_partner_tenants(db)
        await ensure_seed_schedule(db)
        await ensure_platform_fees(db)
        await ensure_partner_payment_accounts(db)
        await ensure_customer_seed_assets(db)
        # Reservas são criadas pelos fluxos manuais de homologação. O seed
        # prepara apenas contas, unidades, veículos, carteira e escalas, para
        # não poluir a fila de reservas a cada recriação do ambiente.

    print("Seed applied.")
    print("Customer login seed: cliente@parkhere.test / 123456")
    print("Parking admin seed: admin@parkhere.test / 123456")
    print("Partner login seed: parceiro@parkhere.test / 123456")
    print("Tour guide login seed: guia@parkhere.test / 123456")


async def refresh_existing_seed(db):
    main_tenant_result = await db.execute(
        select(Tenant).where(Tenant.cnpj == "11222333000144")
    )
    main_tenant = main_tenant_result.scalar_one_or_none()
    if main_tenant is not None:
        main_tenant.name = "ParkHere Valenca Centro"
        main_tenant.email = "operacao.valenca@parkhere.test"
    demo_tenants = await ensure_demo_partner_tenants(db, commit=False)

    parking_specs = {
        "Estacionamento Central ParkHere": {
            "tenant_id": main_tenant.id if main_tenant else None,
            "address": "Rua Conselheiro Ferraz, Centro, Valenca - BA",
            "city": "Valenca",
            "lat": -13.3703,
            "lng": -39.0731,
            "covered_spots": 24,
            "uncovered_spots": 36,
            "vip_spots": 3,
            "large_spots": 4,
            "bus_spots": 1,
            "pickup_spots": 4,
            "weekly_price": 180,
            "covered_first_hour_price": 14,
            "covered_additional_hour_price": 7,
            "covered_daily_price": 52,
            "covered_weekly_price": 230,
            "covered_monthly_price": 380,
            "uncovered_first_hour_price": 10,
            "uncovered_additional_hour_price": 5,
            "uncovered_daily_price": 40,
            "uncovered_weekly_price": 180,
            "uncovered_monthly_price": 300,
            "has_24h_gate": True,
            "work_regime": "three_shifts",
            "has_security_system": True,
            "wants_automatic_access": True,
            "has_automatic_access": False,
        },
        "ParkHere Pelourinho VIP": {
            "id": "f2870de7-2129-49d4-8d3a-9fc990010e21",
            "name": "ParkHere Valenca VIP",
            "tenant_id": demo_tenants["pelourinho"].id,
            "address": "Av. ACM, Centro, Valenca - BA",
            "city": "Valenca",
            "lat": -13.3668,
            "lng": -39.0705,
            "covered_spots": 20,
            "uncovered_spots": 15,
            "vip_spots": 4,
            "large_spots": 2,
            "bus_spots": 0,
            "pickup_spots": 3,
            "weekly_price": 330,
            "covered_first_hour_price": 22,
            "covered_additional_hour_price": 11,
            "covered_daily_price": 90,
            "covered_weekly_price": 390,
            "covered_monthly_price": 680,
            "uncovered_first_hour_price": 18,
            "uncovered_additional_hour_price": 9,
            "uncovered_daily_price": 75,
            "uncovered_weekly_price": 330,
            "uncovered_monthly_price": 560,
            "has_24h_gate": True,
            "work_regime": "three_shifts",
            "has_security_system": True,
            "wants_automatic_access": True,
            "has_automatic_access": False,
        },
        "ParkHere Comercio Express": {
            "name": "ParkHere Valenca Comercio Express",
            "tenant_id": demo_tenants["comercio"].id,
            "address": "Rua Governador Goncalves, Valenca - BA",
            "city": "Valenca",
            "lat": -13.3727,
            "lng": -39.0762,
            "covered_spots": 0,
            "uncovered_spots": 42,
            "vip_spots": 0,
            "large_spots": 3,
            "bus_spots": 0,
            "pickup_spots": 2,
            "weekly_price": 150,
            "covered_first_hour_price": 0,
            "covered_additional_hour_price": 0,
            "covered_daily_price": 0,
            "covered_weekly_price": 0,
            "covered_monthly_price": 0,
            "uncovered_first_hour_price": 8,
            "uncovered_additional_hour_price": 4,
            "uncovered_daily_price": 32,
            "uncovered_weekly_price": 150,
            "uncovered_monthly_price": 240,
            "has_24h_gate": False,
            "has_security_system": True,
            "wants_automatic_access": False,
            "has_automatic_access": False,
        },
        "ParkHere Salvador Barra": {
            "tenant_id": demo_tenants["salvador"].id,
            "address": "Av. Oceanica, Barra, Salvador - BA",
            "city": "Salvador",
            "lat": -13.0091,
            "lng": -38.5327,
            "rating": 4.6,
            "total_spots": 55,
            "available_spots": 16,
            "covered_spots": 20,
            "uncovered_spots": 35,
            "vip_spots": 2,
            "large_spots": 4,
            "bus_spots": 1,
            "pickup_spots": 3,
            "first_hour_price": 14,
            "additional_hour_price": 7,
            "daily_price": 58,
            "weekly_price": 260,
            "monthly_price": 440,
            "covered_first_hour_price": 18,
            "covered_additional_hour_price": 9,
            "covered_daily_price": 72,
            "covered_weekly_price": 320,
            "covered_monthly_price": 540,
            "uncovered_first_hour_price": 14,
            "uncovered_additional_hour_price": 7,
            "uncovered_daily_price": 58,
            "uncovered_weekly_price": 260,
            "uncovered_monthly_price": 440,
            "has_vip_spots": True,
            "has_24h_gate": True,
            "work_regime": "three_shifts",
            "has_security_system": True,
            "wants_automatic_access": False,
            "has_automatic_access": False,
        },
        "ParkHere Sao Paulo Paulista": {
            "tenant_id": demo_tenants["sao_paulo"].id,
            "address": "Av. Paulista, Bela Vista, Sao Paulo - SP",
            "city": "Sao Paulo",
            "lat": -23.5614,
            "lng": -46.6559,
            "rating": 4.8,
            "total_spots": 120,
            "available_spots": 34,
            "covered_spots": 80,
            "uncovered_spots": 40,
            "vip_spots": 8,
            "large_spots": 10,
            "bus_spots": 3,
            "pickup_spots": 8,
            "first_hour_price": 22,
            "additional_hour_price": 12,
            "daily_price": 95,
            "weekly_price": 430,
            "monthly_price": 760,
            "covered_first_hour_price": 28,
            "covered_additional_hour_price": 14,
            "covered_daily_price": 115,
            "covered_weekly_price": 520,
            "covered_monthly_price": 920,
            "uncovered_first_hour_price": 22,
            "uncovered_additional_hour_price": 12,
            "uncovered_daily_price": 95,
            "uncovered_weekly_price": 430,
            "uncovered_monthly_price": 760,
            "has_vip_spots": True,
            "has_24h_gate": True,
            "work_regime": "three_shifts",
            "has_security_system": True,
            "wants_automatic_access": True,
            "has_automatic_access": False,
        },
        "ParkHere Curitiba Batel": {
            "tenant_id": demo_tenants["curitiba"].id,
            "address": "Av. do Batel, Batel, Curitiba - PR",
            "city": "Curitiba",
            "lat": -25.4421,
            "lng": -49.2876,
            "rating": 4.7,
            "total_spots": 70,
            "available_spots": 22,
            "covered_spots": 45,
            "uncovered_spots": 25,
            "vip_spots": 3,
            "large_spots": 5,
            "bus_spots": 1,
            "pickup_spots": 4,
            "first_hour_price": 16,
            "additional_hour_price": 8,
            "daily_price": 65,
            "weekly_price": 290,
            "monthly_price": 510,
            "covered_first_hour_price": 20,
            "covered_additional_hour_price": 10,
            "covered_daily_price": 78,
            "covered_weekly_price": 350,
            "covered_monthly_price": 620,
            "uncovered_first_hour_price": 16,
            "uncovered_additional_hour_price": 8,
            "uncovered_daily_price": 65,
            "uncovered_weekly_price": 290,
            "uncovered_monthly_price": 510,
            "has_vip_spots": False,
            "has_24h_gate": True,
            "work_regime": "three_shifts",
            "has_security_system": True,
            "wants_automatic_access": False,
            "has_automatic_access": False,
        },
        "ESTACIONAMENTO TESTE": {
            "id": "786b3012-1773-445b-807b-5d1b18d2efef",
            "tenant_id": demo_tenants["pelourinho"].id,
            "address": "Rua Conselheiro Ferraz, Centro, Valença - BA",
            "city": "Valenca",
            "lat": -13.3597,
            "lng": -39.0669,
            "rating": 4.5,
            "total_spots": 24,
            "available_spots": 18,
            "covered_spots": 10,
            "uncovered_spots": 14,
            "vip_spots": 2,
            "large_spots": 2,
            "bus_spots": 0,
            "pickup_spots": 2,
            "first_hour_price": 10,
            "additional_hour_price": 5,
            "daily_price": 40,
            "weekly_price": 180,
            "monthly_price": 300,
            "covered_first_hour_price": 14,
            "covered_additional_hour_price": 7,
            "covered_daily_price": 52,
            "covered_weekly_price": 230,
            "covered_monthly_price": 380,
            "uncovered_first_hour_price": 10,
            "uncovered_additional_hour_price": 5,
            "uncovered_daily_price": 40,
            "uncovered_weekly_price": 180,
            "uncovered_monthly_price": 300,
            "has_covered_area": True,
            "has_vip_spots": True,
            "has_24h_gate": False,
            "has_security_system": True,
            "operating_hours": json.dumps({
                "mon": {"open": "07:00", "close": "18:00"},
                "tue": {"open": "07:00", "close": "18:00"},
                "wed": {"open": "07:00", "close": "18:00"},
                "thu": {"open": "07:00", "close": "18:00"},
                "fri": {"open": "07:00", "close": "18:00"},
                "sat": {"open": "08:00", "close": "13:00"},
            }),
            "category_pricing": json.dumps({
                "uncovered": {"first_hour_price": 10, "additional_hour_price": 5, "daily_price": 40, "weekly_price": 180, "monthly_price": 300},
                "covered": {"first_hour_price": 14, "additional_hour_price": 7, "daily_price": 52, "weekly_price": 230, "monthly_price": 380},
                "vip": {"first_hour_price": 22, "additional_hour_price": 11, "daily_price": 90, "weekly_price": 390, "monthly_price": 680},
                "large": {"first_hour_price": 18, "additional_hour_price": 9, "daily_price": 75, "weekly_price": 330, "monthly_price": 560},
            }),
        },
    }
    parking_specs["ParkHere Valenca VIP"] = parking_specs["ParkHere Pelourinho VIP"]
    parking_specs["ParkHere Valenca Comercio Express"] = parking_specs[
        "ParkHere Comercio Express"
    ]

    result = await db.execute(select(Parking).where(Parking.name.in_(parking_specs.keys())))
    existing = {parking.name: parking for parking in result.scalars().all()}

    for parking_name, spec in parking_specs.items():
        if parking_name in {"ParkHere Pelourinho VIP", "ParkHere Comercio Express"}:
            continue

        parking = existing.get(parking_name)
        if parking is None:
            parking = Parking(id=spec.get("id"), name=parking_name, tenant_id=spec["tenant_id"])
            db.add(parking)

        for field, value in spec.items():
            if field != "id" and value is not None:
                setattr(parking, field, value)
        parking.has_covered_area = parking.covered_spots > 0
        parking.has_vip_spots = parking.vip_spots > 0

    for old_name in ["ParkHere Pelourinho VIP", "ParkHere Comercio Express"]:
        parking = existing.get(old_name)
        if parking is None:
            continue
        spec = parking_specs[old_name]
        for field, value in spec.items():
            if value is not None:
                setattr(parking, field, value)
        parking.has_covered_area = parking.covered_spots > 0
        parking.has_vip_spots = parking.vip_spots > 0

    await db.flush()
    await ensure_seed_parking_services(db, commit=False)

    guide = await db.scalar(select(User).where(User.email == "guia@parkhere.test"))
    central = await db.scalar(select(Parking).where(
        Parking.name == "Estacionamento Central ParkHere"
    ))
    if central is not None:
        central.accepts_guide_affiliates = True
        if not central.guide_commission_terms:
            central.guide_commission_terms = json.dumps({
                "daily": {"commission_type": "fixed", "commission_value": 8},
                "weekly": {"commission_type": "percentage", "commission_value": 12},
                "monthly": {"commission_type": "percentage", "commission_value": 15},
                "long_term": {"commission_type": "percentage", "commission_value": 18},
            })
        if guide is not None:
            link = await db.scalar(select(GuideParkingLink).where(
                GuideParkingLink.parking_id == central.id,
                GuideParkingLink.guide_user_id == guide.id,
            ))
            if link is not None:
                link.status = "approved"
                link.commission_terms = central.guide_commission_terms
    if guide is not None:
        await ensure_guide_partner_seed_user(db, user=guide, commit=False)

    await db.commit()


async def ensure_seed_parking_services(db, commit=True):
    service_specs = {
        "Estacionamento Central ParkHere": [
            {"code": "car_wash", "name": "Lava-jato", "price": 30},
            {"code": "tour_guide", "name": "Guia turistico", "price": 50},
        ],
        "ParkHere Valenca VIP": [
            {"code": "car_wash", "name": "Lava-jato premium", "price": 50},
            {"code": "tour_guide", "name": "Guia turistico", "price": 100},
            {"code": "transport", "name": "Transporte", "price": 50},
        ],
        "ParkHere Valenca Comercio Express": [
            {"code": "transport", "name": "Transporte rapido", "price": 25},
        ],
        "ParkHere Salvador Barra": [
            {"code": "car_wash", "name": "Lavagem express", "price": 40},
            {"code": "tour_guide", "name": "Guia Barra", "price": 80},
        ],
        "ParkHere Sao Paulo Paulista": [
            {"code": "car_wash", "name": "Lavagem premium", "price": 65},
            {"code": "transport", "name": "Transfer urbano", "price": 45},
        ],
        "ParkHere Curitiba Batel": [
            {"code": "car_wash", "name": "Lavagem ecologica", "price": 48},
            {"code": "transport", "name": "Transporte executivo", "price": 55},
        ],
        "ESTACIONAMENTO TESTE": [
            {"code": "car_wash", "name": "Lavagem teste", "price": 30},
            {"code": "tour_guide", "name": "Passeio guiado de teste", "price": 50},
        ],
    }

    result = await db.execute(
        select(Parking).where(Parking.name.in_(service_specs.keys()))
    )
    parkings = {parking.name: parking for parking in result.scalars().all()}

    for parking_name, services in service_specs.items():
        parking = parkings.get(parking_name)
        if parking is None:
            continue

        existing_result = await db.execute(
            select(ParkingService).where(ParkingService.parking_id == parking.id)
        )
        existing = {service.code: service for service in existing_result.scalars().all()}

        for spec in services:
            service = existing.get(spec["code"])
            if service is None:
                service = ParkingService(parking_id=parking.id, code=spec["code"])
                db.add(service)

            service.name = spec["name"]
            service.price = spec["price"]
            service.is_active = True

    if commit:
        await db.commit()


async def ensure_demo_partner_tenants(db, commit=True):
    specs = {
        "pelourinho": {
            "id": "01881d44-6445-4868-b7af-d653e677c24f",
            "name": "Valenca Centro Parking Partners",
            "cnpj": "22333444000155",
            "email": "operacao.centro.valenca@parkhere.test",
            "profile_name": "ParkHere Valenca VIP",
            "user_email": "gestor.valenca.vip@parkhere.test",
            "operator_email": "operador.valenca.vip@parkhere.test",
        },
        "comercio": {
            "name": "Valenca Comercio Parking Partners",
            "cnpj": "33444555000166",
            "email": "operacao.comercio.valenca@parkhere.test",
            "profile_name": "ParkHere Valenca Comercio Express",
            "user_email": "gestor.valenca.comercio@parkhere.test",
            "operator_email": "operador.valenca.comercio@parkhere.test",
        },
        "salvador": {
            "name": "Salvador Barra Parking Partners",
            "cnpj": "44555666000177",
            "email": "operacao.barra.salvador@parkhere.test",
            "profile_name": "ParkHere Salvador Barra",
            "user_email": "gestor.salvador.barra@parkhere.test",
            "operator_email": "operador.salvador.barra@parkhere.test",
        },
        "sao_paulo": {
            "name": "Sao Paulo Paulista Parking Partners",
            "cnpj": "55666777000188",
            "email": "operacao.paulista.saopaulo@parkhere.test",
            "profile_name": "ParkHere Sao Paulo Paulista",
            "user_email": "gestor.saopaulo.paulista@parkhere.test",
            "operator_email": "operador.saopaulo.paulista@parkhere.test",
        },
        "curitiba": {
            "name": "Curitiba Batel Parking Partners",
            "cnpj": "66777888000199",
            "email": "operacao.batel.curitiba@parkhere.test",
            "profile_name": "ParkHere Curitiba Batel",
            "user_email": "gestor.curitiba.batel@parkhere.test",
            "operator_email": "operador.curitiba.batel@parkhere.test",
        },
    }
    tenants = {}

    for key, spec in specs.items():
        result = await db.execute(select(Tenant).where(Tenant.cnpj == spec["cnpj"]))
        tenant = result.scalar_one_or_none()
        if tenant is None:
            tenant = Tenant(
                id=spec.get("id"),
                name=spec["name"],
                cnpj=spec["cnpj"],
                email=spec["email"],
                plan=PlanEnum.PRO,
                status=TenantStatusEnum.TRIAL,
            )
            db.add(tenant)
            await db.flush()
        else:
            tenant.name = spec["name"]
            tenant.email = spec["email"]

        tenants[key] = tenant

        result = await db.execute(select(User).where(User.email == spec["user_email"]))
        user = result.scalar_one_or_none()
        if user is None:
            db.add(
                User(
                    tenant_id=tenant.id,
                    name=spec["profile_name"],
                    firt_name="Parceiro",
                    email=spec["user_email"],
                    password_hash=hash_password("123456"),
                    phone="71999992222",
                    phone_verified=True,
                    email_verified=True,
                    role=UserRoleEnum.PARTNER_MANAGER,
                )
            )
        else:
            user.tenant_id = tenant.id
            user.role = UserRoleEnum.PARTNER_MANAGER
            user.is_active = True

        result = await db.execute(
            select(PartnerProfile).where(PartnerProfile.tenant_id == tenant.id)
        )
        profile = result.scalar_one_or_none()
        if profile is None:
            db.add(
                PartnerProfile(
                    tenant_id=tenant.id,
                    service_type="parking",
                    company_name=spec["profile_name"],
                    cnpj=spec["cnpj"],
                    registration_status="active",
                    responsible_name=spec["profile_name"],
                    has_insurance=True,
                    insurance_provider="Seguro Parceiro Seed",
                    instagram="@parkhere.seed",
                    website="https://parkhere.test",
                    social_links="https://instagram.com/parkhere.seed",
                    approval_status="approved",
                )
            )
        else:
            profile.service_type = "parking"
            profile.company_name = spec["profile_name"]
            profile.approval_status = "approved"

        await ensure_partner_payment_accounts(db, tenant_id=tenant.id, commit=False)
        await _ensure_seed_user(
            db,
            tenant_id=tenant.id,
            email=spec["operator_email"],
            name=f"Operador {spec['profile_name']}",
            first_name="Operador",
            phone="71999996666",
            role=UserRoleEnum.OPERATOR,
            permissions=json.dumps(DEFAULT_OPERATOR_PERMISSIONS),
        )

    if commit:
        await db.commit()

    return tenants


async def ensure_seed_schedule(db, commit=True):
    """Prepare a two-unit fixture: one staffed shift and one open overlapping slot.

    The overlap is intentional in the test data: the manager can verify that
    assigning the same operator to both units is rejected by the API.
    """
    tenant = await db.scalar(select(Tenant).where(Tenant.cnpj == "22333444000155"))
    if tenant is None:
        return
    matrix = await db.scalar(select(Parking).where(
        Parking.tenant_id == tenant.id,
        Parking.name == "ParkHere Valenca VIP",
    ))
    branch = await db.scalar(select(Parking).where(
        Parking.tenant_id == tenant.id,
        Parking.name == "ESTACIONAMENTO TESTE",
    ))
    if matrix is None or branch is None:
        return

    operator = await db.scalar(select(User).where(User.email == "operador.valenca.vip@parkhere.test"))
    if operator is None:
        return
    second_operator = await _ensure_seed_user(
        db,
        tenant_id=tenant.id,
        email="operador.valenca.filial@parkhere.test",
        name="Operador de apoio Valença",
        first_name="Operador",
        phone="71999996667",
        role=UserRoleEnum.OPERATOR,
        permissions=json.dumps(DEFAULT_OPERATOR_PERMISSIONS),
    )
    for operator_id, parking in (
        (operator.id, matrix),
        (operator.id, branch),
        (second_operator.id, branch),
    ):
        assignment = await db.scalar(select(OperatorParkingAssignment).where(
            OperatorParkingAssignment.operator_id == operator_id,
            OperatorParkingAssignment.parking_id == parking.id,
        ))
        if assignment is None:
            db.add(OperatorParkingAssignment(operator_id=operator_id, parking_id=parking.id))

    fixture_day = (datetime.now() + timedelta(days=2)).replace(hour=0, minute=0, second=0, microsecond=0)
    next_day = fixture_day + timedelta(days=1)
    fixtures = (
        (matrix.id, operator.id, fixture_day.replace(hour=8), fixture_day.replace(hour=16)),
        (branch.id, None, fixture_day.replace(hour=8), fixture_day.replace(hour=16)),
        (branch.id, second_operator.id, next_day.replace(hour=9), next_day.replace(hour=17)),
    )
    for parking_id, operator_id, starts_at, ends_at in fixtures:
        shift = await db.scalar(select(OperatorWorkShift).where(
            OperatorWorkShift.parking_id == parking_id,
            OperatorWorkShift.starts_at == starts_at,
            OperatorWorkShift.ends_at == ends_at,
        ))
        if shift is None:
            db.add(OperatorWorkShift(
                parking_id=parking_id,
                operator_id=operator_id,
                starts_at=starts_at,
                ends_at=ends_at,
            ))
        else:
            shift.operator_id = operator_id

    if commit:
        await db.commit()


async def ensure_partner_seed_user(db, commit=True):
    result = await db.execute(select(Tenant).where(Tenant.cnpj == "11222333000144"))
    tenant = result.scalar_one_or_none()
    if tenant is None:
        return

    result = await db.execute(select(User).where(User.email == "parceiro@parkhere.test"))
    user = result.scalar_one_or_none()
    if user is None:
        user = User(
            tenant_id=tenant.id,
            name="Parceiro Estacionamento",
            firt_name="Parceiro",
            email="parceiro@parkhere.test",
            password_hash=hash_password("123456"),
            phone="71999991111",
            phone_verified=True,
            email_verified=True,
            role=UserRoleEnum.PARTNER_MANAGER,
        )
        db.add(user)
    else:
        user.tenant_id = tenant.id
        user.role = UserRoleEnum.PARTNER_MANAGER
        user.phone_verified = True
        user.email_verified = True
        user.is_active = True

    if commit:
        await db.commit()


async def ensure_guide_partner_seed_user(db, user=None, commit=True):
    """Keep the demo guide as an independent partner tenant.

    Affiliations reference the guide's user ID, so moving its tenant does not
    break existing approved parking links or earned reservation attribution.
    """
    if user is None:
        user = await db.scalar(select(User).where(User.email == "guia@parkhere.test"))
    if user is None:
        user = User(
            name="Guia Turístico ParkHere",
            firt_name="Guia",
            email="guia@parkhere.test",
            password_hash=hash_password("123456"),
            phone="71999992222",
            phone_verified=True,
            email_verified=True,
            role=UserRoleEnum.TOUR_GUIDE,
        )
        db.add(user)
        await db.flush()

    guide_tenant = await db.scalar(select(Tenant).where(Tenant.cnpj == "99900000000001"))
    if guide_tenant is None:
        guide_tenant = Tenant(
            name="Guia Turístico ParkHere",
            cnpj="99900000000001",
            email="guia@parkhere.test",
            plan=PlanEnum.FREE,
            status=TenantStatusEnum.TRIAL,
        )
        db.add(guide_tenant)
        await db.flush()

    user.tenant_id = guide_tenant.id
    user.role = UserRoleEnum.TOUR_GUIDE
    user.is_active = True

    profile = await db.scalar(select(PartnerProfile).where(
        PartnerProfile.tenant_id == guide_tenant.id
    ))
    if profile is None:
        db.add(PartnerProfile(
            tenant_id=guide_tenant.id,
            service_type="tour_guide",
            company_name="Guia Turístico ParkHere",
            cnpj="99900000000001",
            document_type="cnpj",
            document_number="99900000000001",
            registration_status="active",
            responsible_name="Guia Turístico ParkHere",
            approval_status="approved",
        ))
    else:
        profile.service_type = "tour_guide"
        profile.company_name = "Guia Turístico ParkHere"
        profile.approval_status = "approved"

    if commit:
        await db.commit()


async def ensure_system_admin_seed_user(db, commit=True):
    result = await db.execute(select(User).where(User.email == "admin@parkhere.test"))
    user = result.scalar_one_or_none()
    if user is None:
        db.add(
            User(
                tenant_id=None,
                name="Admin Master ParkHere",
                firt_name="Admin",
                email="admin@parkhere.test",
                password_hash=hash_password("123456"),
                phone="71999990000",
                phone_verified=True,
                email_verified=True,
                role=UserRoleEnum.SUPER_ADMIN,
            )
        )
    else:
        user.tenant_id = None
        user.name = "Admin Master ParkHere"
        user.firt_name = "Admin"
        user.role = UserRoleEnum.SUPER_ADMIN
        user.phone_verified = True
        user.email_verified = True
        user.is_active = True

    if commit:
        await db.commit()


async def ensure_descriptive_seed_users(db, commit=True):
    result = await db.execute(select(Tenant).where(Tenant.cnpj == "11222333000144"))
    tenant = result.scalar_one_or_none()
    if tenant is None:
        return

    await _ensure_seed_user(
        db,
        tenant_id=tenant.id,
        email="gestor.central@parkhere-valenca.test",
        name="Gestor Central ParkHere",
        first_name="Gestor",
        phone="71999994444",
        role=UserRoleEnum.PARTNER_MANAGER,
    )
    await _ensure_seed_user(
        db,
        tenant_id=tenant.id,
        email="operador.central@parkhere-valenca.test",
        name="Operador Central ParkHere",
        first_name="Operador",
        phone="71999995555",
        role=UserRoleEnum.OPERATOR,
        permissions=json.dumps(DEFAULT_OPERATOR_PERMISSIONS),
    )

    if commit:
        await db.commit()


async def cleanup_example_seed_users(db, commit=True):
    await db.execute(
        delete(User).where(
            User.email.in_(
                [
                    "cliente.parceiro@estacionamento1.com",
                    "user.operador@estacionamento1.com",
                    "gestor.central@parkhere-salvador.test",
                    "operador.central@parkhere-salvador.test",
                ]
            )
        )
    )
    if commit:
        await db.commit()


async def _ensure_seed_user(
    db,
    *,
    tenant_id: str | None,
    email: str,
    name: str,
    first_name: str,
    phone: str,
    role: UserRoleEnum,
    permissions: str | None = None,
):
    result = await db.execute(select(User).where(User.email == email))
    user = result.scalar_one_or_none()
    if user is None:
        db.add(
            User(
                tenant_id=tenant_id,
                name=name,
                firt_name=first_name,
                email=email,
                password_hash=hash_password("123456"),
                phone=phone,
                phone_verified=True,
                email_verified=True,
                role=role,
                permissions=permissions,
            )
        )
        await db.flush()
        return await db.scalar(select(User).where(User.email == email))

    user.tenant_id = tenant_id
    user.name = name
    user.firt_name = first_name
    user.phone = phone
    user.password_hash = hash_password("123456")
    user.phone_verified = True
    user.email_verified = True
    user.role = role
    user.permissions = permissions
    user.is_active = True
    return user


async def ensure_partner_operator_seed_user(db, commit=True):
    result = await db.execute(select(Tenant).where(Tenant.cnpj == "11222333000144"))
    tenant = result.scalar_one_or_none()
    if tenant is None:
        return

    result = await db.execute(select(User).where(User.email == "operador@parkhere.test"))
    user = result.scalar_one_or_none()
    if user is None:
        user = User(
            tenant_id=tenant.id,
            name="Operador Estacionamento",
            firt_name="Operador",
            email="operador@parkhere.test",
            password_hash=hash_password("123456"),
            phone="71999993333",
            phone_verified=True,
            email_verified=True,
            role=UserRoleEnum.OPERATOR,
            permissions=json.dumps(DEFAULT_OPERATOR_PERMISSIONS),
        )
        db.add(user)
    else:
        user.tenant_id = tenant.id
        user.role = UserRoleEnum.OPERATOR
        user.permissions = json.dumps(DEFAULT_OPERATOR_PERMISSIONS)
        user.phone_verified = True
        user.email_verified = True
        user.is_active = True

    if commit:
        await db.commit()


async def ensure_partner_profile(db, tenant_id=None, commit=True):
    if tenant_id is None:
        result = await db.execute(select(Tenant).where(Tenant.cnpj == "11222333000144"))
        tenant = result.scalar_one_or_none()
        if tenant is None:
            return
        tenant_id = tenant.id

    result = await db.execute(
        select(PartnerProfile).where(PartnerProfile.tenant_id == tenant_id)
    )
    profile = result.scalar_one_or_none()
    if profile is None:
        profile = PartnerProfile(
            tenant_id=tenant_id,
            service_type="parking",
            company_name="ParkHere Valenca Centro",
            cnpj="11222333000144",
            registration_status="active",
            responsible_name="Parceiro Estacionamento",
            has_insurance=True,
            insurance_provider="Seguro Parceiro Seed",
            instagram="@parkhere.seed",
            website="https://parkhere.test",
            social_links="https://instagram.com/parkhere.seed",
            approval_status="approved",
        )
        db.add(profile)
    else:
        profile.service_type = "parking"
        profile.company_name = "ParkHere Valenca Centro"
        profile.cnpj = "11222333000144"
        profile.registration_status = "active"
        profile.responsible_name = "Parceiro Estacionamento"
        profile.has_insurance = True
        profile.insurance_provider = "Seguro Parceiro Seed"
        profile.instagram = "@parkhere.seed"
        profile.website = "https://parkhere.test"
        profile.social_links = "https://instagram.com/parkhere.seed"
        profile.approval_status = "approved"

    if commit:
        await db.commit()


async def ensure_customer_seed_assets(db, commit=True):
    result = await db.execute(select(User).where(User.email == "cliente@parkhere.test"))
    customer = result.scalar_one_or_none()
    if customer is None:
        return

    result = await db.execute(select(Vehicle).where(Vehicle.id == SEED_VEHICLE_ID))
    vehicle = result.scalar_one_or_none()
    if vehicle is None:
        db.add(
            Vehicle(
                id=SEED_VEHICLE_ID,
                user_id=customer.id,
                nickname="Meu carro",
                plate="PKH1A23",
                brand="Toyota",
                model="Corolla",
                color="Prata",
                vehicle_document="CRLV-2026-TESTE",
                ownership_type="owner",
                is_active=True,
            )
        )
    else:
        vehicle.user_id = customer.id
        vehicle.is_active = True
        vehicle.brand = "Toyota"
        vehicle.model = "Corolla"

    document_result = await db.execute(
        select(DriverDocument).where(DriverDocument.user_id == customer.id)
    )
    if document_result.scalar_one_or_none() is None:
        db.add(
            DriverDocument(
                user_id=customer.id,
                document_type="CNH",
                document_number="CNH123456789",
                is_verified=True,
            )
        )

    card_result = await db.execute(
        select(WalletPaymentMethod).where(
            WalletPaymentMethod.user_id == customer.id,
            WalletPaymentMethod.method_type == "credit_card",
        )
    )
    existing_card = card_result.scalar_one_or_none()
    if existing_card is None:
        db.add(
            WalletPaymentMethod(
                user_id=customer.id,
                method_type="credit_card",
                label="Visa final 4242",
                last_four="4242",
                card_brand="Visa",
                cardholder_name="Cliente Teste",
                expiration_month=12,
                expiration_year=2030,
                is_active=True,
            )
        )
    else:
        existing_card.card_brand = existing_card.card_brand or "Visa"
        existing_card.cardholder_name = existing_card.cardholder_name or "Cliente Teste"
        existing_card.expiration_month = existing_card.expiration_month or 12
        existing_card.expiration_year = existing_card.expiration_year or 2030

    # Customer Pix keys are not payout accounts; Pix is generated at checkout.
    await db.execute(
        delete(WalletPaymentMethod).where(
            WalletPaymentMethod.user_id == customer.id,
            WalletPaymentMethod.method_type == "pix",
        )
    )

    if commit:
        await db.commit()


async def ensure_seed_reservations(db, commit=True):
    customer_result = await db.execute(
        select(User).where(User.email == "cliente@parkhere.test")
    )
    customer = customer_result.scalar_one_or_none()
    parking_result = await db.execute(
        select(Parking)
        .where(Parking.city.in_(["Valença", "Valenca"]))
        .order_by(Parking.created_at.asc())
    )
    parking = parking_result.scalars().first()
    if customer is None or parking is None:
        return

    service_snapshot = json.dumps(
        [{"code": "car_wash", "name": "Lava-jato", "price": 30.0}]
    )
    scenarios = [
        {
            "marker": "seed_pre_reserved_pending",
            "status": "pre_reserved",
            "payment_status": "pending_checkin",
            "pricing_plan": "hourly",
            "duration_hours": 1,
            "base_amount": 10,
            "services_amount": 0,
            "platform_fee_amount": 2,
            "final_total": 12,
            "checked_in_at": None,
            "checked_out_at": None,
            "services": "[]",
            "spot_code": "V003",
            "spot_type": "uncovered",
            "route_minutes": 18,
            "is_manual_arrival": False,
        },
        {
            "marker": "seed_confirmed_paid_with_service",
            "status": "confirmed",
            "payment_status": "paid",
            "pricing_plan": "daily",
            "duration_hours": 1,
            "base_amount": 40,
            "services_amount": 30,
            "platform_fee_amount": 5.5,
            "final_total": 75.5,
            "checked_in_at": None,
            "checked_out_at": None,
            "services": service_snapshot,
            "spot_code": "V004",
            "spot_type": "covered",
            "route_minutes": 1,
            "is_manual_arrival": True,
        },
        {
            "marker": "seed_checked_in_pending_checkout_payment",
            "status": "checked_in",
            "payment_status": "pending_checkin",
            "pricing_plan": "hourly",
            "duration_hours": 2,
            "base_amount": 15,
            "services_amount": 0,
            "platform_fee_amount": 2.25,
            "final_total": 17.25,
            "checked_in_at": datetime.utcnow() - timedelta(hours=1),
            "checked_out_at": None,
            "services": "[]",
            "spot_code": "V005",
            "spot_type": "large",
            "route_minutes": 1,
            "is_manual_arrival": True,
        },
        {
            "marker": "seed_checked_in_paid",
            "status": "checked_in",
            "payment_status": "paid",
            "pricing_plan": "hourly",
            "duration_hours": 3,
            "base_amount": 20,
            "services_amount": 0,
            "platform_fee_amount": 2.5,
            "final_total": 22.5,
            "checked_in_at": datetime.utcnow() - timedelta(hours=4),
            "checked_out_at": None,
            "services": "[]",
            "spot_code": "V006",
            "spot_type": "vip",
            "route_minutes": 1,
            "is_manual_arrival": True,
        },
        {
            "marker": "seed_completed_paid",
            "status": "completed",
            "payment_status": "paid",
            "pricing_plan": "daily",
            "duration_hours": 1,
            "base_amount": 40,
            "services_amount": 0,
            "platform_fee_amount": 3.5,
            "final_total": 43.5,
            "checked_in_at": datetime.utcnow() - timedelta(hours=4),
            "checked_out_at": datetime.utcnow() - timedelta(hours=1),
            "services": "[]",
            "spot_code": "V007",
            "spot_type": "pickup",
            "route_minutes": 1,
            "is_manual_arrival": True,
        },
        {
            "marker": "seed_expired_pre_reservation",
            "status": "cancelled",
            "payment_status": "expired",
            "pricing_plan": "daily",
            "duration_hours": 24,
            "base_amount": 40,
            "services_amount": 0,
            "platform_fee_amount": 4,
            "final_total": 44,
            "checked_in_at": None,
            "checked_out_at": None,
            "services": "[]",
            "spot_code": None,
            "spot_type": "uncovered",
            "route_minutes": 10,
            "is_manual_arrival": False,
            "expired_fixture": True,
        },
    ]

    for scenario in scenarios:
        existing_result = await db.execute(
            select(Reservation).where(
                Reservation.parking_id == parking.id,
                Reservation.notification_status == scenario["marker"],
            )
        )
        reservation = existing_result.scalar_one_or_none()
        if reservation is None:
            reservation = Reservation(
                parking_id=parking.id,
                user_id=customer.id,
                vehicle_id=SEED_VEHICLE_ID,
                notification_status=scenario["marker"],
            )
            db.add(reservation)

        reservation.route_minutes = scenario["route_minutes"]
        reservation.arrival_estimate_at = (
            datetime.utcnow() - timedelta(minutes=10)
            if scenario.get("expired_fixture")
            else datetime.utcnow() + timedelta(minutes=scenario["route_minutes"])
        )
        reservation.hold_expires_at = reservation.arrival_estimate_at
        reservation.estimated_total = scenario["final_total"]
        reservation.spot_code = scenario["spot_code"]
        reservation.spot_type = scenario["spot_type"]
        reservation.is_manual_arrival = scenario["is_manual_arrival"]
        reservation.pricing_plan = scenario["pricing_plan"]
        reservation.duration_hours = scenario["duration_hours"]
        reservation.base_amount = scenario["base_amount"]
        reservation.services_amount = scenario["services_amount"]
        reservation.platform_fee_amount = scenario["platform_fee_amount"]
        reservation.final_total = scenario["final_total"]
        reservation.selected_services_snapshot = scenario["services"]
        selected_snapshot = json.loads(scenario["services"] or "[]")
        selected_codes = [
            item["code"] for item in selected_snapshot if item.get("code")
        ]
        reservation.terms_accepted_at = datetime.utcnow()
        reservation.terms_version = TERMS_VERSION
        reservation.terms_locale = "pt_BR"
        reservation.accepted_terms_snapshot = json.dumps(
            build_terms_snapshot(selected_codes, "pt_BR"), ensure_ascii=False
        )
        reservation.platform_fee_snapshot = "[]"
        reservation.status = scenario["status"]
        reservation.payment_status = scenario["payment_status"]
        reservation.checked_in_at = scenario["checked_in_at"]
        reservation.checked_out_at = scenario["checked_out_at"]
        reservation.cancelled_at = datetime.utcnow() - timedelta(hours=1) if scenario.get("expired_fixture") else None
        reservation.cancelled_by_user_id = None
        reservation.cancellation_reason = (
            "Pré-reserva expirada automaticamente."
            if scenario.get("expired_fixture")
            else None
        )
        reservation.cancellation_fee_amount = 0
        reservation.cancellation_credit_amount = 0
        reservation.checkout_grace_minutes = 10
        reservation.checkout_excess_minutes = 0
        reservation.checkout_excess_amount = 0
        reservation.checkout_excess_paid_at = None

    if commit:
        await db.commit()


async def ensure_platform_fees(db, commit=True):
    fee_specs = {
        "parking": {
            "fee_mode": "hybrid",
            "fixed_amount": 0,
            "percentage": 1,
            "min_fee": 0,
            "max_fee": None,
        },
        "car_wash": {
            "fee_mode": "hybrid",
            "fixed_amount": 2,
            "percentage": 8,
            "min_fee": 2,
            "max_fee": 12,
        },
        "insurance": {
            "fee_mode": "percentage",
            "fixed_amount": 0,
            "percentage": 10,
            "min_fee": 0,
            "max_fee": None,
        },
        "transport": {
            "fee_mode": "hybrid",
            "fixed_amount": 2.50,
            "percentage": 7,
            "min_fee": 2.50,
            "max_fee": 15,
        },
        "tour_guide": {
            "fee_mode": "percentage",
            "fixed_amount": 0,
            "percentage": 10,
            "min_fee": 0,
            "max_fee": None,
        },
        "vehicle_rental_customer": {
            "fee_mode": "percentage",
            "fixed_amount": 0,
            "percentage": 1,
            "min_fee": 0,
            "max_fee": None,
        },
        "vehicle_rental_partner": {
            "fee_mode": "percentage",
            "fixed_amount": 0,
            "percentage": 3,
            "min_fee": 0,
            "max_fee": None,
        },
        "tourism_customer": {
            "fee_mode": "percentage",
            "fixed_amount": 0,
            "percentage": 1,
            "min_fee": 0,
            "max_fee": None,
        },
        "tourism_partner": {
            "fee_mode": "percentage",
            "fixed_amount": 0,
            "percentage": 3,
            "min_fee": 0,
            "max_fee": None,
        },
        "guide_commission": {
            "fee_mode": "percentage",
            "fixed_amount": 0,
            "percentage": 20,
            "min_fee": 0,
            "max_fee": None,
        },
        "cancellation": {
            "fee_mode": "hybrid",
            "fixed_amount": 1.00,
            "percentage": 3,
            "min_fee": 1.00,
            "max_fee": 10,
        },
        "establishment": {
            "fee_mode": "percentage",
            "fixed_amount": 0,
            "percentage": 0,
            "min_fee": 0,
            "max_fee": None,
        },
        # Serviço extra dentro da unidade: a gestão pode ajustar a taxa global
        # e o override por parceiro/unidade no painel administrativo.
        "additional_services": {
            "fee_mode": "percentage",
            "fixed_amount": 0,
            "percentage": 0,
            "min_fee": 0,
            "max_fee": None,
        },
        # Rates applied by every reservation module. Modules that split the
        # customer and partner side use these explicit keys; legacy parking
        # rows remain available for backward compatibility.
        "reservation_customer": {
            "fee_mode": "percentage", "fixed_amount": 0, "percentage": 1,
            "min_fee": 0, "max_fee": None,
        },
        "reservation_partner": {
            "fee_mode": "percentage", "fixed_amount": 0, "percentage": 3,
            "min_fee": 0, "max_fee": None,
        },
    }

    result = await db.execute(
        select(PlatformFee).where(PlatformFee.service_type.in_(fee_specs.keys()))
    )
    existing = {fee.service_type: fee for fee in result.scalars().all()}

    for service_type, spec in fee_specs.items():
        fee = existing.get(service_type)
        if fee is None:
            fee = PlatformFee(service_type=service_type)
            db.add(fee)

        fee.fee_mode = spec["fee_mode"]
        fee.fixed_amount = spec["fixed_amount"]
        fee.percentage = spec["percentage"]
        fee.min_fee = spec["min_fee"]
        fee.max_fee = spec["max_fee"]
        fee.is_active = True

    if commit:
        await db.commit()


async def ensure_partner_payment_accounts(db, tenant_id=None, commit=True):
    if tenant_id is None:
        result = await db.execute(
            select(Tenant).where(Tenant.cnpj == "11222333000144")
        )
        tenant = result.scalar_one_or_none()
        if tenant is None:
            return
        tenant_id = tenant.id

    result = await db.execute(
        select(PartnerPaymentAccount).where(
            PartnerPaymentAccount.tenant_id == tenant_id,
            PartnerPaymentAccount.provider == "mercado_pago",
            PartnerPaymentAccount.is_default.is_(True),
        )
    )
    account = result.scalar_one_or_none()
    if account is None:
        account = PartnerPaymentAccount(
            tenant_id=tenant_id,
            provider="mercado_pago",
            provider_account_id="mp_seller_parkhere_seed",
            account_label="Mercado Pago parceiro seed (nao conectado)",
            status="pending_verification",
            is_default=True,
            is_active=True,
        )
        db.add(account)
    else:
        account.provider_account_id = "mp_seller_parkhere_seed"
        account.account_label = "Mercado Pago parceiro seed (nao conectado)"
        account.status = "pending_verification"
        account.is_active = True

    if commit:
        await db.commit()


if __name__ == "__main__":
    asyncio.run(seed())
