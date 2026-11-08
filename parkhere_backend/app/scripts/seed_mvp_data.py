import asyncio
import json
from datetime import datetime, timedelta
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
from app.modules.platform_fees.models import PlatformFee, PartnerPlatformFee
from app.modules.partners.models import PartnerProfile
from app.modules.partners.operator_assignment_models import OperatorParkingAssignment, OperatorWorkShift
from app.modules.partners.work_schedule_models import OperatorWorkProfile
from app.modules.partners.guide_models import GuideParkingLink
from app.modules.partners.guide_service_models import GuideService
from app.modules.partners.permission_profile_models import PartnerPermissionProfile
from app.modules.payments.models import PartnerPaymentAccount
from app.modules.reservations.models import Reservation
from app.modules.rentals.models import RentalCompany, RentalVehicle, RentalPlan, RentalVehicleGroup, RentalMaintenance, RentalReservation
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
]
SEED_VEHICLE_ID = "00000000-0000-0000-0000-000000000001"


async def seed():
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all)

    # The homologation dataset is intentionally small and deterministic.  Keep
    # the legacy seed helpers below for reference, but use this path by default
    # so local resets never recreate unrelated cities or reservations.
    await seed_homologation_valenca()
    return


async def seed_homologation_valenca():
    """Reset and create the single-park homologation scenario used by QA."""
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
            name="ServiceHub Locadora Valença",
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
            status=TenantStatusEnum.ACTIVE,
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
            status=TenantStatusEnum.ACTIVE,
        )
        db.add(cotia_tenant)
        await db.flush()

        admin = User(
            name="Administrador ParkHere", firt_name="Administrador",
            email="admin@parkhere.test", password_hash=hash_password("123456"),
            phone="75999990000", phone_verified=True, email_verified=True,
            role=UserRoleEnum.SUPER_ADMIN,
        )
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
            phone="75988887777", phone_verified=True, email_verified=True,
            role=UserRoleEnum.CUSTOMER,
        )
        rental_manager = User(
            tenant_id=rental_tenant.id, name="Gestor ServiceHub Locadora", firt_name="Gestor",
            email="gestor.locadora@servicehub.test", password_hash=hash_password("123456"),
            phone="75999990100", phone_verified=True, email_verified=True,
            role=UserRoleEnum.PARTNER_MANAGER,
        )
        hybrid_manager = User(
            tenant_id=hybrid_tenant.id, name="Gestor ServiceHub Mobilidade", firt_name="Gestor",
            email="gestor.mobilidade@servicehub.test", password_hash=hash_password("123456"),
            phone="75999990101", phone_verified=True, email_verified=True,
            role=UserRoleEnum.PARTNER_MANAGER,
        )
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
        db.add_all([admin, manager, *operators, customer, rental_manager, hybrid_manager, cotia_manager, cotia_operator])
        await db.flush()

        parking = Parking(
            tenant_id=tenant.id, name="ParkHere Valença 24h",
            address="Rua Desembargador Amâncio de Souza, 709, Valença - BA",
            street="Rua Desembargador Amâncio de Souza", number="709",
            neighborhood="Centro", postal_code="45400-000", city="Valença",
            lat=-13.3703, lng=-39.0731, rating=5.0,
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

        hybrid_parking = Parking(
            tenant_id=hybrid_tenant.id, name="ServiceHub Mobilidade Estacionamento",
            address="Rua das Palmeiras, 120, Valença - BA",
            street="Rua das Palmeiras", number="120", neighborhood="Centro",
            postal_code="45400-000", city="Valença", lat=-13.3712, lng=-39.0719,
            rating=4.8, total_spots=24, available_spots=24, covered_spots=10,
            uncovered_spots=14, vip_spots=0, large_spots=0, bus_spots=0,
            pickup_spots=0, moto_home_spots=0, has_covered_area=True,
            has_24h_gate=True, has_security_system=True, is_active=True,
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
            is_active=True, accepts_guide_affiliates=True, work_regime="commercial",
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

        db.add(PartnerProfile(
            tenant_id=tenant.id, service_type="parking", company_name="ParkHere Valença",
            cnpj=tenant.cnpj, document_type="cnpj", document_number=tenant.cnpj,
            registration_status="active", responsible_name=manager.name,
            approval_status="approved",
        ))
        db.add(PartnerProfile(
            tenant_id=rental_tenant.id, service_type="vehicle_rental",
            company_name="ServiceHub Locadora Valença", cnpj=rental_tenant.cnpj,
            document_type="cnpj", document_number=rental_tenant.cnpj,
            registration_status="active", responsible_name=rental_manager.name,
            approval_status="approved",
        ))
        db.add(PartnerProfile(
            tenant_id=hybrid_tenant.id, service_type="parking",
            company_name="ServiceHub Mobilidade Valença", cnpj=hybrid_tenant.cnpj,
            document_type="cnpj", document_number=hybrid_tenant.cnpj,
            registration_status="active", responsible_name=hybrid_manager.name,
            approval_status="approved",
        ))
        db.add(PartnerProfile(
            tenant_id=cotia_tenant.id, service_type="parking",
            company_name="ServiceHub Estacionamento Cotia", cnpj=cotia_tenant.cnpj,
            document_type="cnpj", document_number=cotia_tenant.cnpj,
            registration_status="active", responsible_name=cotia_manager.name,
            city="Cotia", latitude=-23.628874, longitude=-46.909681,
            approval_status="approved",
        ))

        # A locadora is a separate partner account. Its fleet remains isolated
        # from parking inventory while the platform can consolidate reports.
        rental_company = RentalCompany(
            tenant_id=rental_tenant.id,
            name="ServiceHub Locadora Valença",
            service_type="vehicle_rental",
            unit_kind="branch",
            address="Rua Desembargador Amâncio de Souza, 709, Valença - BA",
            city="Valença",
            latitude=-13.3703,
            longitude=-39.0731,
            cnpj=rental_tenant.cnpj,
            is_active=True,
        )
        db.add(rental_company)
        await db.flush()
        rental_groups = [
            RentalVehicleGroup(company_id=rental_company.id, name='Econômico', code='ECON', vehicle_type='car', description='Compactos para deslocamentos urbanos.', suggested_price_per_day=159, is_default=True),
            RentalVehicleGroup(company_id=rental_company.id, name='SUV conforto', code='SUV', vehicle_type='suv', description='Mais espaço para viagens e bagagem.', suggested_price_per_day=249, is_default=True),
            RentalVehicleGroup(company_id=rental_company.id, name='Duas rodas', code='MOTO', vehicle_type='motorcycle', description='Motocicletas para mobilidade ágil.', suggested_price_per_day=89, is_default=True),
        ]
        db.add_all(rental_groups)
        await db.flush()
        rental_vehicles = [
            RentalVehicle(company_id=rental_company.id, group_id=rental_groups[0].id, vehicle_type="car", brand="Toyota", model="Yaris", year=2025, plate="RNT1A25", price_per_day=159, status="available", vehicle_condition="used", current_odometer=9200, last_service_odometer=0),
            RentalVehicle(company_id=rental_company.id, group_id=rental_groups[1].id, vehicle_type="suv", brand="Chevrolet", model="Tracker", year=2025, plate="RNT2B25", price_per_day=249, status="available"),
            RentalVehicle(company_id=rental_company.id, group_id=rental_groups[2].id, vehicle_type="motorcycle", brand="Honda", model="CG 160", year=2024, plate="RNT3C24", price_per_day=89, status="available"),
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
            RentalPlan(company_id=rental_company.id, group_id=rental_groups[0].id, name="Diária econômica", description="Plano diário com quilometragem controlada.", vehicle_type="car", price_per_day=159, price_per_week=990, price_per_month=3200, deposit_amount=500, mileage_limit_per_day=200, included_items=["Proteção básica"]),
            RentalPlan(company_id=rental_company.id, group_id=rental_groups[1].id, name="SUV conforto", description="SUV para viagens e deslocamentos longos.", vehicle_type="suv", price_per_day=249, price_per_week=1540, price_per_month=4990, deposit_amount=800, mileage_limit_per_day=250, included_items=["Proteção básica", "Assistência 24h"]),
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
            address="Rua das Palmeiras, 120, Valença - BA",
            city="Valença",
            latitude=-13.3712,
            longitude=-39.0719,
            cnpj=hybrid_tenant.cnpj,
            is_active=True,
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

        cotia_rental = RentalCompany(
            tenant_id=cotia_tenant.id,
            name="ServiceHub Locadora Cotia",
            service_type="vehicle_rental", unit_kind="branch",
            address="Avenida Doutor Odair Pacheco Pedroso, 1393, Cotia - SP",
            city="Cotia", latitude=-23.6284, longitude=-46.9089,
            cnpj=cotia_tenant.cnpj, is_active=True,
        )
        db.add(cotia_rental)
        await db.flush()
        cotia_groups = [
            RentalVehicleGroup(company_id=cotia_rental.id, name="Econômico com ar", code="ECON", vehicle_type="car", description="Compactos econômicos para uso urbano, com ar-condicionado.", suggested_price_per_day=169, is_default=True),
            RentalVehicleGroup(company_id=cotia_rental.id, name="Motocicleta urbana", code="MOTO", vehicle_type="motorcycle", description="Motocicletas práticas para deslocamentos na região.", suggested_price_per_day=95, is_default=True),
        ]
        db.add_all(cotia_groups)
        await db.flush()
        cotia_vehicles = [
            RentalVehicle(company_id=cotia_rental.id, group_id=cotia_groups[0].id, vehicle_type="car", brand="Fiat", model="Mobi", year=2025, plate="COT1A25", price_per_day=169, status="available", photo_urls=[], specifications={"air_conditioning": True, "seats": 5}),
            RentalVehicle(company_id=cotia_rental.id, group_id=cotia_groups[1].id, vehicle_type="motorcycle", brand="Honda", model="CG 160", year=2024, plate="COT2B24", price_per_day=95, status="available", photo_urls=[], specifications={"engine_cc": 160}),
        ]
        db.add_all(cotia_vehicles)
        db.add_all([
            RentalPlan(company_id=cotia_rental.id, group_id=cotia_groups[0].id, name="Diária econômico Cotia", description="Carro compacto com ar-condicionado e assistência básica.", vehicle_type="car", price_per_day=169, price_per_week=1050, price_per_month=3400, deposit_amount=500, mileage_limit_per_day=200, included_items=["Proteção básica"]),
            RentalPlan(company_id=cotia_rental.id, group_id=cotia_groups[1].id, name="Diária motocicleta Cotia", description="Motocicleta urbana com capacete incluso.", vehicle_type="motorcycle", price_per_day=95, price_per_week=590, price_per_month=1900, deposit_amount=250, mileage_limit_per_day=180, included_items=["Capacete"]),
        ])
        await db.flush()
        # Reservas de locação cobrem os estados principais para a homologação
        # sem misturar o inventário da unidade de estacionamento.
        reservation_now = datetime.now(ZoneInfo("America/Sao_Paulo")).replace(second=0, microsecond=0)
        db.add_all([
            RentalReservation(
                tenant_id=cotia_tenant.id, user_id=customer.id,
                company_id=cotia_rental.id, vehicle_id=cotia_vehicles[0].id,
                start_date=reservation_now + timedelta(days=1), end_date=reservation_now + timedelta(days=3),
                total_price=338, base_amount=338, final_total=365.04,
                customer_fee_amount=27.04, platform_fee_amount=27.04,
                establishment_fee_amount=16.90, payment_status="pending", status="pending",
                km_start=9200,
            ),
            RentalReservation(
                tenant_id=cotia_tenant.id, user_id=customer.id,
                company_id=cotia_rental.id, vehicle_id=cotia_vehicles[1].id,
                start_date=reservation_now - timedelta(hours=2), end_date=reservation_now + timedelta(days=1),
                total_price=95, base_amount=95, final_total=102.60,
                customer_fee_amount=7.60, platform_fee_amount=7.60,
                establishment_fee_amount=4.75, payment_status="paid", status="checked_in",
                km_start=1200,
            ),
            RentalReservation(
                tenant_id=cotia_tenant.id, user_id=customer.id,
                company_id=cotia_rental.id, vehicle_id=cotia_vehicles[0].id,
                start_date=reservation_now - timedelta(days=5), end_date=reservation_now - timedelta(days=3),
                total_price=338, base_amount=338, final_total=365.04,
                customer_fee_amount=27.04, platform_fee_amount=27.04,
                establishment_fee_amount=16.90, payment_status="paid", status="completed",
                km_start=7000, km_end=7240,
            ),
        ])

        guide_tenants = [
            Tenant(name="Guia Valença Histórico", cnpj="33333444000155", email="guia1@servicehub.test", plan=PlanEnum.FREE, status=TenantStatusEnum.ACTIVE),
            Tenant(name="Guia Valença Natureza", cnpj="44444555000166", email="guia2@servicehub.test", plan=PlanEnum.FREE, status=TenantStatusEnum.ACTIVE),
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

        # Turno mínimo da unidade de Cotia para validar escopo de operador.
        db.add(OperatorParkingAssignment(operator_id=cotia_operator.id, parking_id=cotia_parking.id))
        db.add(OperatorWorkProfile(operator_id=cotia_operator.id, parking_id=cotia_parking.id,
                                   daily_hours=8, lunch_minutes=60,
                                   work_modality="commercial", days_off="[]", bank_hours=0))
        cotia_day = now
        db.add(OperatorWorkShift(operator_id=cotia_operator.id, parking_id=cotia_parking.id,
                                 starts_at=cotia_day + timedelta(hours=6),
                                 ends_at=cotia_day + timedelta(hours=14)))

        db.add(Vehicle(id=SEED_VEHICLE_ID, user_id=customer.id, nickname="Meu carro",
                       plate="PKH1A23", brand="Toyota", model="Corolla", color="Prata",
                       vehicle_document="CRLV-2026-TESTE", ownership_type="owner",
                       is_active=True, vehicle_type="car"))
        db.add(WalletPaymentMethod(user_id=customer.id, method_type="card",
                                  label="Cartão de teste", last_four="4242",
                                  card_brand="Visa", cardholder_name="Cliente de Homologação",
                                  expiration_month=12, expiration_year=2030, is_active=True))
        db.add(PartnerPaymentAccount(
            tenant_id=tenant.id, provider="mercado_pago",
            provider_account_id="mp_test_seller_valenca", account_label="Conta de teste",
            pix_key="teste@parkhere.test", account_holder_name=tenant.name,
            account_holder_document=tenant.cnpj, verification_status="test",
            status="active", is_default=True, is_active=True,
        ))
        for service_type, mode, fixed, percentage in [
            ("parking", "percentage", 0, 5),
            ("additional_services", "percentage", 0, 5),
            ("guide_commission", "percentage", 0, 10),
            # Locação: a taxa do cliente entra no total pago; a taxa do
            # parceiro é retida do repasse, ambas congeladas na reserva.
            ("vehicle_rental_customer", "percentage", 0, 8),
            ("vehicle_rental_partner", "percentage", 0, 5),
            ("cancellation", "fixed", 5, 0),
            ("module", "percentage", 0, 3),
        ]:
            db.add(PlatformFee(service_type=service_type, fee_mode=mode,
                               fixed_amount=fixed, percentage=percentage,
                               min_fee=0, is_active=True))
        db.add_all([
            PartnerPlatformFee(tenant_id=rental_tenant.id, service_type="vehicle_rental_customer", fee_mode="percentage", percentage=8, fixed_amount=0, min_fee=0, is_active=True),
            PartnerPlatformFee(tenant_id=rental_tenant.id, service_type="vehicle_rental_partner", fee_mode="percentage", percentage=5, fixed_amount=0, min_fee=0, is_active=True),
            PartnerPlatformFee(tenant_id=hybrid_tenant.id, service_type="vehicle_rental_customer", fee_mode="percentage", percentage=7, fixed_amount=0, min_fee=0, is_active=True),
            PartnerPlatformFee(tenant_id=hybrid_tenant.id, service_type="vehicle_rental_partner", fee_mode="percentage", percentage=4, fixed_amount=0, min_fee=0, is_active=True),
        ])
        for feature in ("financial_management", "dashboard", "convenience"):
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
            ("convenience", 29.90, False),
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
            tenant.id, rental_tenant.id, hybrid_tenant.id, cotia_tenant.id,
            *(guide_tenant.id for guide_tenant in guide_tenants),
        ]
        for tenant_id in homologation_tenants:
            for feature_key, price in (
                ("financial_management", 49.90),
                ("dashboard", 39.90),
                ("convenience", 29.90),
                ("rental_management", 49.90),
                ("rental_operations", 69.90),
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
        await ensure_seed_reservations(db, commit=False)
        await db.commit()
        print("Seed de homologação criado: estacionamento, locadora, dois guias, empresa híbrida e cenários de reservas.")
        print("admin@parkhere.test / gestor@parkhere.test / operador1..3@parkhere.test / cliente@parkhere.test - senha 123456")
        print("Locadora: gestor.locadora@servicehub.test / senha 123456")
        print("Empresa híbrida: gestor.mobilidade@servicehub.test / senha 123456")
        print("Cotia: gestor.cotia@servicehub.test / operador.cotia@servicehub.test - senha 123456")
        print("Guias: guia1@servicehub.test e guia2@servicehub.test - senha 123456")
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
            "fixed_amount": 1.50,
            "percentage": 5,
            "min_fee": 1.50,
            "max_fee": 15,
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
            "percentage": 8,
            "min_fee": 0,
            "max_fee": None,
        },
        "vehicle_rental_partner": {
            "fee_mode": "percentage",
            "fixed_amount": 0,
            "percentage": 5,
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
