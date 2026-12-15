import os
import dotenv

dotenv.load_dotenv()


def _int_env(name: str, default: int) -> int:
    value = os.getenv(name)
    if value in (None, ""):
        return default
    return int(value)


def _bool_env(name: str, default: bool) -> bool:
    value = os.getenv(name)
    if value is None or value == "":
        return default
    return value.strip().lower() in {"1", "true", "yes", "on"}


class Settings:
    DATABASE_URL: str = os.getenv("DATABASE_URL")
    JWT_SECRET: str = os.getenv("JWT_SECRET")
    SECRET_KEY: str = os.getenv("SECRET_KEY")
    SMTP_HOST: str = os.getenv("SMTP_HOST")
    SMTP_PORT: int = _int_env("SMTP_PORT", 587)
    SMTP_USER: str = os.getenv("SMTP_USER")
    SMTP_PASSWORD: str = os.getenv("SMTP_PASSWORD")
    SMTP_FROM: str = os.getenv("SMTP_FROM")
    EMAIL_ENABLED: bool = _bool_env("EMAIL_ENABLED", True)
    # SES can be used through its SMTP endpoint without changing application
    # code.  Keep the provider explicit so homologation can remain disabled.
    EMAIL_PROVIDER: str = os.getenv("EMAIL_PROVIDER", "smtp")
    AWS_REGION: str = os.getenv("AWS_REGION", "sa-east-1")
    # MFA remains opt-in until the transactional e-mail provider is configured.
    # Homologation sets this explicitly to false; keeping the default disabled
    # also prevents a fresh local deployment from trapping users on an
    # unreachable verification step.
    MFA_ENABLED: bool = _bool_env("MFA_ENABLED", False)

    ACCESS_TOKEN_EXPIRE_MINUTES: int = _int_env("ACCESS_TOKEN_EXPIRE_MINUTES", 360)
    MFA_EXPIRATION_MINUTES: int = _int_env("MFA_EXPIRATION_MINUTES", 10)
    MFA_SECRET_KEY: str = os.getenv("MFA_SECRET_KEY")
    PAYMENT_PROVIDER: str = os.getenv("PAYMENT_PROVIDER", "mock")
    MERCADO_PAGO_ACCESS_TOKEN: str = os.getenv("MERCADO_PAGO_ACCESS_TOKEN")
    MERCADO_PAGO_PUBLIC_KEY: str = os.getenv("MERCADO_PAGO_PUBLIC_KEY")
    MERCADO_PAGO_WEBHOOK_SECRET: str = os.getenv("MERCADO_PAGO_WEBHOOK_SECRET")
    MERCADO_PAGO_API_BASE_URL: str = os.getenv("MERCADO_PAGO_API_BASE_URL", "https://api.mercadopago.com")
    MERCADO_PAGO_WEBHOOK_URL: str = os.getenv("MERCADO_PAGO_WEBHOOK_URL")
    # FCM HTTP v1 is opt-in. Tokens are only sent when a provider adapter is
    # configured; no Firebase secret is ever bundled into Flutter.
    PUSH_ENABLED: bool = _bool_env("PUSH_ENABLED", False)
    FCM_PROJECT_ID: str = os.getenv("FCM_PROJECT_ID")
    FCM_SERVICE_ACCOUNT_JSON: str = os.getenv("FCM_SERVICE_ACCOUNT_JSON")
    PUBLIC_APP_URL: str = os.getenv("PUBLIC_APP_URL", "http://localhost:3000")
    ANDROID_DOWNLOAD_URL: str = os.getenv("ANDROID_DOWNLOAD_URL", "")
    IOS_DOWNLOAD_URL: str = os.getenv("IOS_DOWNLOAD_URL", "")

settings = Settings()
