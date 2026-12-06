import re

from typing import Literal
from pydantic import BaseModel, Field, field_validator


PARTNER_SERVICE_TYPES = {
    'parking',
    'vehicle_rental',
    'tour_guide',
    'affiliate',
    'sports_field',
    'tourism_company',
}


def _digits(value: str, label: str, lengths: set[int]) -> str:
    value = re.sub(r'\D', '', value or '')
    if len(value) not in lengths or len(set(value)) == 1:
        raise ValueError(f'{label} invalido')
    return value


def _phone(value: str | None) -> str | None:
    if value is None:
        return value
    value = re.sub(r'\D', '', value)
    if value.startswith('55') and len(value) in {12, 13}:
        value = value[2:]
    if len(value) not in {10, 11} or (len(value) == 11 and value[2] != '9'):
        raise ValueError('Telefone brasileiro invalido')
    return value


def _cpf(value: str) -> str:
    return _digits(value, 'CPF', {11})


def _email(value: str) -> str:
    """Normalize e-mail while allowing reserved domains in local homologation.

    Domains such as ``servicehub.test`` are intentionally non-deliverable and
    are rejected by ``EmailStr``'s deliverability-aware validator. They are
    valid test identities for our local/CI seeds, so validate their syntax
    explicitly; real domains still use email-validator's normal rules.
    """
    value = (value or '').strip().lower()
    match = re.fullmatch(r"[^\s@]+@([^\s@]+)", value)
    if not match:
        raise ValueError('E-mail inválido')
    domain = match.group(1)
    if domain.endswith(('.test', '.local', '.invalid')):
        return value
    try:
        from email_validator import validate_email
        return validate_email(value, check_deliverability=False).normalized
    except Exception as exc:
        raise ValueError('E-mail inválido') from exc


def _cnpj(value: str) -> str:
    return _digits(value, 'CNPJ', {14})


class PartnerSignupDocument(BaseModel):
    # A documento pessoal pode ser enviado como arquivo único (PDF, por
    # exemplo) ou em frente/verso quando capturado pela câmera.
    document_type: Literal[
        'alvara',
        'rg',
        'cnh',
        'rg_front',
        'rg_back',
        'cnh_front',
        'cnh_back',
        'insurance_policy',
    ]
    file_name: str
    content_base64: str

class RegisterParkingSchema(BaseModel):
    tenant_name: str
    cnpj: str
    name: str
    firt_name: str
    phone: str
    email: str
    password: str

    _validate_cnpj = field_validator('cnpj')(_cnpj)
    _validate_phone = field_validator('phone')(_phone)
    _validate_email = field_validator('email')(_email)

class CreateUserRequest(BaseModel):
    name: str
    firt_name: str
    email: str
    password: str
    phone: str | None
    role: str  # operator ou tour_guide
    commission_type: str | None  # percentage ou fixed
    commission_value: float | None
class CustomerSignupRequest(BaseModel):
    name: str
    firt_name: str
    email: str
    password: str
    cpf: str
    phone: str
    phone_is_whatsapp: bool = False

    _validate_cpf = field_validator('cpf')(_cpf)
    _validate_phone = field_validator('phone')(_phone)
    _validate_email = field_validator('email')(_email)


class PartnerSignupRequest(BaseModel):
    service_type: str
    company_name: str = Field(min_length=2, max_length=40)
    document_type: Literal['cpf', 'cnpj']
    document_number: str
    responsible_name: str
    email: str
    password: str
    phone: str | None = None
    phone_is_whatsapp: bool = False
    has_insurance: bool = False
    insurance_provider: str | None = None
    # `website` was exposed by the first version of the app, but the profile
    # already stores Instagram separately. Keep it only as an input alias so
    # older clients do not break while new clients send `instagram`.
    instagram: str | None = Field(default=None, max_length=255)
    website: str | None = Field(default=None, max_length=255, exclude=True)
    documents: list["PartnerSignupDocument"] = Field(default_factory=list)

    _validate_phone = field_validator('phone')(_phone)
    _validate_email = field_validator('email')(_email)

    @field_validator('document_number')
    @classmethod
    def validate_document_number(cls, value: str, info) -> str:
        document_type = info.data.get('document_type')
        return _digits(value, document_type.upper() if document_type else 'Documento', {11} if document_type == 'cpf' else {14})

    @field_validator('service_type')
    @classmethod
    def validate_service_type(cls, value: str) -> str:
        value = value.strip().lower()
        if value not in PARTNER_SERVICE_TYPES:
            raise ValueError('Tipo de servico de parceiro invalido')
        return value

    @field_validator('company_name', 'responsible_name', 'instagram', mode='before')
    @classmethod
    def normalize_text_fields(cls, value: str | None) -> str | None:
        if value is None:
            return None
        cleaned = value.strip()
        return cleaned or None


    
class LoginRequest(BaseModel):
    email: str
    password: str
    account_type: str | None = None

class TokenResponse(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    role: str
    account_type: str
    tenant_id: str | None = None
    must_change_password: bool = False

class MFARequest(BaseModel):
    mfa_token: str
    code: str

class MFASendRequest(BaseModel):
    mfa_token: str
    method: str  # "email" ou "sms"

class MFAValidateRequest(BaseModel):
    mfa_token: str
    code: str

class EmailCodeRequest(BaseModel):
    email: str

class VerifyEmailCodeRequest(BaseModel):
    email_token: str
    code: str

class PasswordResetRequest(BaseModel):
    email: str

class VerifyPasswordResetCodeRequest(BaseModel):
    reset_token: str
    code: str

class CompletePasswordResetRequest(BaseModel):
    reset_token: str
    code: str
    new_password: str


class CompleteFirstAccessPasswordRequest(BaseModel):
    new_password: str = Field(min_length=8, max_length=128)


class ActivateFirstAccessRequest(CompleteFirstAccessPasswordRequest):
    activation_token: str = Field(min_length=20, max_length=4096)
