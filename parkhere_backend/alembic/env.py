from logging.config import fileConfig
from sqlalchemy import engine_from_config
from sqlalchemy import pool
from alembic import context

from app.core.database import Base
from app.core.config import settings
from sqlalchemy.engine import make_url
from app.modules.customer_assets.models import DriverDocument, Vehicle, WalletPaymentMethod
from app.modules.parkings.models import Parking, ParkingService
from app.modules.parkings.convenience_models import (
    ParkingConvenienceProduct,
    ParkingConvenienceCategory,
    ParkingConvenienceSale,
    ParkingConvenienceSaleItem,
    ParkingConvenienceSettings,
    ParkingConvenienceOrder,
    ParkingConvenienceOrderItem,
)
from app.modules.partners.models import PartnerProfile
from app.modules.partners.guide_models import GuideParkingLink
from app.modules.partners.affiliate_models import AffiliateServiceLink
from app.modules.partners.guide_service_models import GuideService
from app.modules.partners.document_models import PartnerDocument
from app.modules.payments.models import PartnerPaymentAccount, PaymentTransaction, PartnerFeeDebt, PartnerFeeSettlement
from app.modules.tenants.models.tenant_models import Tenant
from app.modules.users.models.user_model import User
from app.modules.partners.operator_package_models import OperatorPackageRequest
from app.modules.partners.financial_models import FinancialAccount, FinancialCostCenter, FinancialEntry, FinancialPayrollRecord
from app.modules.partners.work_schedule_models import OperatorWorkProfile, OperatorScheduleHistory
from app.modules.partners.operator_assignment_models import OperatorWorkShift
from app.modules.reservations.models import Reservation
from app.modules.platform_fees.models import (
    PlatformFee,
    PartnerPlatformFee,
    ParkingPlatformFee,
    PartnerFeatureEntitlement,
    PartnerFeatureRequest,
    EmailTemplate,
    AdminAuditLog,
)
from app.modules.rentals.models import RentalCompany, RentalVehicle, RentalReservation, RentalCheckin, RentalCheckout, RentalPlan, RentalMaintenance, RentalItem, RentalContract, RentalFine, RentalVehicleGroup, RentalCustomerProfile
from app.modules.tourism.models import TourismUnit, TourismOffer, TourismReservation
from app.modules.notifications.models import PushDeviceToken, Notification


config = context.config
if settings.DATABASE_URL:
    migration_url = make_url(settings.DATABASE_URL).set(drivername="mysql+pymysql")
    config.set_main_option("sqlalchemy.url", migration_url.render_as_string(hide_password=False).replace("%", "%%"))

if config.config_file_name is not None:
    fileConfig(config.config_file_name)

target_metadata = Base.metadata


def run_migrations_offline():
    url = config.get_main_option("sqlalchemy.url")
    context.configure(
        url=url,
        target_metadata=target_metadata,
        literal_binds=True,
        dialect_opts={"paramstyle": "named"},
    )

    with context.begin_transaction():
        context.run_migrations()


def run_migrations_online():
    connectable = engine_from_config(
        config.get_section(config.config_ini_section),
        prefix="sqlalchemy.",
        poolclass=pool.NullPool,
    )

    with connectable.connect() as connection:
        context.configure(
            connection=connection,
            target_metadata=target_metadata,
        )

        with context.begin_transaction():
            context.run_migrations()


if context.is_offline_mode():
    run_migrations_offline()
else:
    run_migrations_online()
