from datetime import date, datetime
import json
from typing import Any
from pydantic import BaseModel, ConfigDict, EmailStr, Field, field_validator, model_validator

class RentalCompanyCreate(BaseModel):
    parent_parking_id: str | None = None
    parent_unit_id: str | None = None
    parent_service_type: str | None = Field(default=None, max_length=40)
    name: str = Field(min_length=2, max_length=120)
    responsible_name: str | None = Field(default=None, max_length=160)
    document_type: str | None = Field(default=None, pattern=r"^(cpf|cnpj)$")
    document_number: str | None = Field(default=None, max_length=20)
    address: str | None = Field(default=None, max_length=200)
    city: str | None = Field(default=None, max_length=120)
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)
    cnpj: str | None = Field(default=None, max_length=20)
    logo_file_url: str | None = Field(default=None, max_length=500)
    operating_hours: dict[str, Any] = Field(default_factory=dict)

class RentalCompanyOut(RentalCompanyCreate):
    model_config = ConfigDict(from_attributes=True)
    id: str
    tenant_id: str
    is_active: bool
    service_type: str
    unit_kind: str
    settings: dict[str, Any] = Field(default_factory=dict)
    terms_file_url: str | None = None

    @field_validator("operating_hours", mode="before")
    @classmethod
    def normalize_operating_hours(cls, value):
        if value in (None, ""):
            return {}
        if isinstance(value, str):
            try:
                value = json.loads(value)
            except json.JSONDecodeError:
                return {}
        return value if isinstance(value, dict) else {}

    @field_validator("settings", mode="before")
    @classmethod
    def normalize_settings(cls, value):
        if value in (None, ""):
            return {}
        if isinstance(value, str):
            try:
                value = json.loads(value)
            except json.JSONDecodeError:
                return {}
        return value if isinstance(value, dict) else {}


class RentalCompanyUpdate(BaseModel):
    operating_hours: dict[str, Any] | None = None
    settings: dict[str, Any] | None = None
    contract_text: str | None = Field(default=None, max_length=30000)

class VehicleCreate(BaseModel):
    company_id: str
    group_id: str | None = None
    vehicle_type: str = Field(default="car", pattern=r"^(car|motorcycle|bicycle|quadricycle|suv|pickup|van|scooter|bus|truck|motorhome|electric_car)$")
    model: str = Field(min_length=1, max_length=120)
    brand: str = Field(min_length=1, max_length=80)
    price_per_day: float = Field(gt=0)
    plate: str | None = Field(default=None, max_length=20)
    year: int | None = Field(default=None, ge=1950, le=2100)
    manufacture_year: int | None = Field(default=None, ge=1950, le=2100)
    crlv_code: str | None = Field(default=None, max_length=40)
    renavam: str | None = Field(default=None, max_length=20)
    chassis: str | None = Field(default=None, max_length=40)
    crlv_file_url: str | None = Field(default=None, max_length=500)
    photo_urls: list[str] = Field(default_factory=list, max_length=8)
    specifications: dict[str, Any] = Field(default_factory=dict)
    vehicle_condition: str = Field(default="new", pattern=r"^(new|used)$")
    current_odometer: int = Field(default=0, ge=0)
    last_service_odometer: int | None = Field(default=None, ge=0)

    @model_validator(mode="after")
    def used_vehicle_has_service_odometer(self):
        if self.vehicle_condition == "used" and self.last_service_odometer is None:
            raise ValueError("Informe a quilometragem da última revisão para veículo usado")
        return self

class VehicleOut(VehicleCreate):
    model_config = ConfigDict(from_attributes=True)
    id: str
    status: str
    is_active: bool
    vehicle_condition: str = "new"
    current_odometer: int = 0
    last_service_odometer: int | None = None

    @field_validator("photo_urls", mode="before")
    @classmethod
    def normalize_photo_urls(cls, value):
        return value or []

    @field_validator("specifications", mode="before")
    @classmethod
    def normalize_specifications(cls, value):
        return value or {}

class VehicleUpdate(BaseModel):
    group_id: str | None = None
    vehicle_type: str | None = Field(default=None, pattern=r"^(car|motorcycle|bicycle|quadricycle|suv|pickup|van|scooter|bus|truck|motorhome|electric_car)$")
    model: str | None = Field(default=None, min_length=1, max_length=120)
    brand: str | None = Field(default=None, min_length=1, max_length=80)
    price_per_day: float | None = Field(default=None, gt=0)
    plate: str | None = Field(default=None, max_length=20)
    year: int | None = Field(default=None, ge=1950, le=2100)
    manufacture_year: int | None = Field(default=None, ge=1950, le=2100)
    crlv_code: str | None = Field(default=None, max_length=40)
    renavam: str | None = Field(default=None, max_length=20)
    chassis: str | None = Field(default=None, max_length=40)
    photo_urls: list[str] | None = Field(default=None, max_length=8)
    specifications: dict[str, Any] | None = None
    vehicle_condition: str | None = Field(default=None, pattern=r"^(new|used)$")
    current_odometer: int | None = Field(default=None, ge=0)
    last_service_odometer: int | None = Field(default=None, ge=0)

class VehicleGroupCreate(BaseModel):
    company_id: str
    name: str = Field(min_length=2, max_length=120)
    code: str | None = Field(default=None, max_length=20)
    vehicle_type: str = Field(default='car', pattern=r'^(car|motorcycle|bicycle|quadricycle|suv|pickup|van|scooter|bus|truck|motorhome|electric_car)$')
    description: str | None = Field(default=None, max_length=2000)
    suggested_price_per_day: float | None = Field(default=None, gt=0)


class VehicleGroupOut(VehicleGroupCreate):
    model_config = ConfigDict(from_attributes=True)
    id: str
    is_default: bool
    is_active: bool
    is_blocked: bool


class VehicleCatalogOut(BaseModel):
    make: str | None = None
    model: str | None = None
    year: int
    vehicle_type: str
    photo_urls: list[str] = Field(default_factory=list)
    specifications: dict[str, Any] = Field(default_factory=dict)


class RentalPlanCreate(BaseModel):
    company_id: str
    group_id: str | None = None
    name: str = Field(min_length=2, max_length=120)
    description: str | None = Field(default=None, max_length=2000)
    vehicle_type: str | None = Field(default=None, max_length=30)
    price_per_day: float = Field(gt=0)
    price_per_week: float | None = Field(default=None, gt=0)
    price_per_month: float | None = Field(default=None, gt=0)
    deposit_amount: float = Field(default=0, ge=0)
    included_items: list[str] = Field(default_factory=list, max_length=30)
    mileage_limit_per_day: int | None = Field(default=None, ge=0)
    protection_options: list[dict[str, Any]] = Field(default_factory=list, max_length=5)
    reservation_fee_mode: str = Field(default="percentage", pattern=r"^(percentage|fixed)$")
    reservation_fee_value: float = Field(default=0, ge=0)
    reservation_fee_percent: float = Field(default=0, ge=0, le=100)


class RentalPlanOut(RentalPlanCreate):
    model_config = ConfigDict(from_attributes=True)
    id: str
    is_active: bool

    @field_validator("protection_options", mode="before")
    @classmethod
    def normalize_protection_options(cls, value):
        if value in (None, ""):
            return []
        if isinstance(value, str):
            try:
                value = json.loads(value)
            except json.JSONDecodeError:
                return []
        return value if isinstance(value, list) else []

class ReservationCreate(BaseModel):
    company_id: str
    vehicle_id: str
    # Staff-created reservations must explicitly target the customer. A
    # customer booking uses the authenticated user and leaves this empty.
    customer_user_id: str | None = None
    plan_id: str | None = None
    start_date: datetime
    end_date: datetime
    extras: dict[str, Any] | None = None
    affiliate_code: str | None = Field(default=None, max_length=80)
    km_start: int | None = Field(default=None, ge=0)
    protection_code: str = Field(default="basic", pattern=r"^(basic|intermediate|premium)$")
    payment_mode: str = Field(default="full", pattern=r"^(full|reservation_fee)$")
    terms_accepted: bool = False

    @field_validator("end_date")
    @classmethod
    def valid_period(cls, value: datetime, info):
        start = info.data.get("start_date")
        if start and value <= start:
            raise ValueError("end_date must be after start_date")
        return value


class RentalCustomerRegistration(BaseModel):
    """Minimum real customer record created by a rental attendant.

    The verification files are uploaded in separate authenticated requests so
    they never travel in JSON or application logs.
    """

    company_id: str
    name: str = Field(min_length=3, max_length=160)
    cpf: str = Field(min_length=11, max_length=14)
    email: EmailStr
    phone: str = Field(min_length=10, max_length=20)
    phone_is_whatsapp: bool = False
    cnh_number: str | None = Field(default=None, min_length=5, max_length=32)
    face_capture_consent: bool = False

    @field_validator("cpf")
    @classmethod
    def normalize_cpf(cls, value: str) -> str:
        digits = ''.join(char for char in value if char.isdigit())
        if len(digits) != 11 or len(set(digits)) == 1:
            raise ValueError("CPF inválido")
        return digits

    @field_validator("phone")
    @classmethod
    def normalize_phone(cls, value: str) -> str:
        digits = ''.join(char for char in value if char.isdigit())
        if digits.startswith('55') and len(digits) in {12, 13}:
            digits = digits[2:]
        if len(digits) not in {10, 11}:
            raise ValueError("Telefone inválido")
        return digits

    @field_validator("name", "cnh_number", mode="before")
    @classmethod
    def normalize_text(cls, value):
        if value is None:
            return None
        value = str(value).strip()
        return value or None


class RentalCustomerProfileOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    user_id: str
    name: str
    cpf: str | None = None
    email: str
    phone: str | None = None
    phone_is_whatsapp: bool = False
    cnh_number: str | None = None
    cnh_valid_until: date | None = None
    cnh_validation_status: str = 'not_informed'
    has_cnh_document: bool = False
    has_cnh_back_document: bool = False
    cnh_document_is_pdf: bool = False
    has_live_face_photo: bool = False
    identity_capture_consent: bool = False
    identity_verified: bool = False
    account_created_now: bool = False
    onboarding_delivery: str | None = None

class ReservationOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: str
    tenant_id: str
    user_id: str
    company_id: str
    vehicle_id: str
    vehicle_name: str | None = None
    company_name: str | None = None
    customer_name: str | None = None
    customer_cpf: str | None = None
    customer_email: str | None = None
    customer_phone: str | None = None
    plan_id: str | None = None
    start_date: datetime
    end_date: datetime
    total_price: float
    base_amount: float = 0
    customer_fee_amount: float = 0
    establishment_fee_amount: float = 0
    platform_fee_amount: float = 0
    final_total: float = 0
    platform_fee_snapshot: list[dict[str, Any]] = Field(default_factory=list)
    status: str
    approval_status: str = "approved"
    approval_mode_snapshot: str = "automatic"
    payment_status: str = "pending"
    payment_method: str | None = None
    payment_surcharge_percent: float = 0
    payment_surcharge_amount: float = 0
    payment_installments: int = 1
    payment_installment_amount: float = 0
    payment_total_amount: float = 0
    extras: dict[str, Any] | None = None
    km_start: int | None = None
    km_end: int | None = None
    protection_code: str = "basic"
    protection_price_per_day: float = 0
    payment_mode: str = "full"
    reservation_fee_amount: float = 0
    balance_due_amount: float = 0
    payment_hold_status: str = "pending"
    reservation_fee_status: str = "pending"
    cancelled_fee_amount: float = 0
    affiliate_code: str | None = None
    affiliate_commission_amount: float = 0
    operator_commission_amount: float = 0
    created_at: datetime
    updated_at: datetime

    @field_validator("platform_fee_snapshot", mode="before")
    @classmethod
    def normalize_fee_snapshot(cls, value):
        if value in (None, ""):
            return []
        if isinstance(value, str):
            try:
                value = json.loads(value)
            except json.JSONDecodeError:
                return []
        return value if isinstance(value, list) else []

    @field_validator("extras", mode="before")
    @classmethod
    def normalize_extras(cls, value):
        if value in (None, ""):
            return None
        if isinstance(value, str):
            try:
                value = json.loads(value)
            except json.JSONDecodeError:
                return None
        return value if isinstance(value, dict) else None


class RentalPaymentInput(BaseModel):
    method: str = Field(default="pix", pattern=r"^(pix|credit_card|debit_card|cash)$")
    payment_mode: str | None = Field(default=None, pattern=r"^(full|reservation_fee)$")
    installments: int = Field(default=1, ge=1, le=24)
    surcharge_percent: float = Field(default=0, ge=0, le=100)
    surcharge_amount: float = Field(default=0, ge=0)

    @model_validator(mode="after")
    def validate_surcharge(self):
        if self.surcharge_percent > 0 and self.surcharge_amount > 0:
            raise ValueError("Informe o acréscimo em percentual ou em valor, não os dois")
        if self.method != "credit_card" and self.installments != 1:
            raise ValueError("Parcelamento só está disponível para cartão de crédito")
        return self


class RentalManualPaymentConfirmation(RentalPaymentInput):
    """MVP-only staff confirmation of a payment received outside the app.

    This is intentionally separate from provider confirmation.  Mercado Pago
    will later update the same fields through an authenticated webhook.
    """

class CheckinCreate(BaseModel):
    reservation_id: str
    km: int | None = Field(default=None, ge=0)
    photos: list[str] = Field(default_factory=list, max_length=8)
    items: dict[str, Any] | None = None
    notes: str | None = Field(default=None, max_length=1000)

class CheckoutCreate(CheckinCreate):
    damage_fine: float = Field(default=0, ge=0)


class MaintenanceCreate(BaseModel):
    vehicle_id: str
    maintenance_type: str = Field(min_length=2, max_length=40)
    description: str | None = Field(default=None, max_length=2000)
    performed_at: datetime
    next_due_at: datetime | None = None
    odometer: int | None = Field(default=None, ge=0)
    interval_km: int | None = Field(default=None, ge=1, le=1_000_000)
    next_due_odometer: int | None = Field(default=None, ge=0)
    cost: float | None = Field(default=None, ge=0)
    parts: list[str] = Field(default_factory=list, max_length=30)
    part_details: list[dict[str, Any]] = Field(default_factory=list, max_length=30)
    photo_urls: list[str] = Field(default_factory=list, max_length=8)
    incident: str | None = Field(default=None, max_length=4000)
    status: str = Field(default="completed", pattern=r"^(scheduled|in_progress|completed|cancelled)$")


class MaintenanceOut(MaintenanceCreate):
    model_config = ConfigDict(from_attributes=True)
    id: str

    @field_validator("parts", "part_details", "photo_urls", mode="before")
    @classmethod
    def normalize_json_lists(cls, value):
        if value in (None, ""):
            return []
        if isinstance(value, str):
            try:
                value = json.loads(value)
            except json.JSONDecodeError:
                return []
        return value if isinstance(value, list) else []


class RentalItemCreate(BaseModel):
    company_id: str
    name: str = Field(min_length=2, max_length=100)
    category: str = Field(default="accessory", min_length=2, max_length=40)
    description: str | None = Field(default=None, max_length=2000)
    price_per_day: float = Field(default=0, ge=0)


class RentalItemOut(RentalItemCreate):
    model_config = ConfigDict(from_attributes=True)
    id: str
    is_active: bool


class RentalContractOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: str
    reservation_id: str
    version: str
    terms_text: str
    status: str
    customer_accepted_at: datetime | None = None
    partner_accepted_at: datetime | None = None
    pdf_path: str | None = None
    partner_terms_file_url: str | None = None


class ContractAccept(BaseModel):
    # customer_on_site is a manual consent witnessed by the rental team at
    # pickup; it stays distinct from an authenticated customer-session click.
    role: str = Field(pattern=r"^(customer|customer_on_site|partner)$")


class FineCreate(BaseModel):
    reservation_id: str
    vehicle_id: str
    fine_type: str = Field(min_length=2, max_length=40)
    occurred_at: datetime
    amount: float = Field(gt=0)
    evidence_url: str | None = Field(default=None, max_length=500)
    notes: str | None = Field(default=None, max_length=2000)


class FineOut(FineCreate):
    model_config = ConfigDict(from_attributes=True)
    id: str
    status: str


class RentalAlertOut(BaseModel):
    type: str
    severity: str
    vehicle_id: str
    reservation_id: str | None = None
    message: str
    due_at: datetime | None = None
