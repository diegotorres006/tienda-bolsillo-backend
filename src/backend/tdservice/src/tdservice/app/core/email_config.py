import os
from importlib import resources
from json import load

from pydantic import BaseModel

from tdservice.app.core.config import get_env as _get_env
from tdservice.app.core.config import get_env_int as _get_env_int


class EmailConfig(BaseModel):
    email_provider: str | None = None
    smtp_email_api_key: str | None = None
    smtp_email_api_url: str | None = None
    smtp_email_from: str | None = None
    smtp_email_from_name: str | None = None
    smtp_email_template_id: str | None = None
    app_base_url: str | None = None
    api_public_base_url: str | None = None
    reset_password_endpoint: str | None = None
    smtp_server: str | None = None
    smtp_port: int | None = None
    smtp_username: str | None = None
    smtp_password: str | None = None
    verification_code_expiration_hours: int | None = 6


def get_value(data: dict, key: str, env: str, default=None):
    """Env var > config.json (nunca presente en despliegues reales) > default.
    Delega el lookup de env var en config.py para no duplicar esa logica."""
    return _get_env(env, data.get(key, default))


def get_int_value(data: dict, key: str, env: str, default=None):
    return _get_env_int(env, data.get(key, default))


def load_email_config(config_path: str = "config.json") -> EmailConfig:
    data = {}

    package_name = __package__.split(".")[0] if __package__ else "tdservice"

    try:
        with resources.files(package_name).joinpath(config_path).open(
            "r", encoding="utf-8"
        ) as f:
            data = load(f)
    except FileNotFoundError:
        pass

    smtp_email_from = get_value(data, "smtp_email_from", "SMTP_EMAIL_FROM")

    return EmailConfig(
        email_provider=get_value(
            data,
            "email_provider",
            "EMAIL_PROVIDER",
            "smtp2go",
        ),
        smtp_email_api_key=get_value(
            data,
            "smtp_email_api_key",
            "SMTP_EMAIL_API_KEY",
        ),
        smtp_email_api_url=get_value(
            data,
            "smtp_email_api_url",
            "SMTP_EMAIL_API_URL",
            "https://api.smtp2go.com/v3/email/send",
        ),
        smtp_email_from=smtp_email_from,
        smtp_email_from_name=get_value(
            data,
            "smtp_email_from_name",
            "SMTP_EMAIL_FROM_NAME",
            "Tienda Bolsillo",
        ),
        smtp_email_template_id=get_value(
            data,
            "smtp_email_template_id",
            "SMTP_EMAIL_TEMPLATE_ID",
        ),
        app_base_url=get_value(
            data,
            "app_base_url",
            "APP_BASE_URL",
            "http://localhost:3000",
        ),
        # Dominio público de ESTE backend (no el frontend web): sirve la
        # página /verify que el botón del email de verificación usa para
        # redirigir al esquema tiendabolsillo:// -- Gmail y otros clientes
        # de correo no respetan links con esquema personalizado dentro del
        # cuerpo del mensaje, así que el botón necesita ser https:// para
        # que el cliente de correo lo abra, y de ahí la página redirige.
        api_public_base_url=get_value(
            data,
            "api_public_base_url",
            "API_PUBLIC_BASE_URL",
            "https://api.tiendabolsillo.com",
        ),
        reset_password_endpoint=get_value(
            data,
            "reset_password_endpoint",
            "RESET_PASSWORD_ENDPOINT",
            "/reset-password",
        ),
        smtp_server=get_value(
            data,
            "smtp_server",
            "SMTP_SERVER",
            "smtp.gmail.com",
        ),
        smtp_port=get_int_value(
            data,
            "smtp_port",
            "SMTP_PORT",
            587,
        ),
        smtp_username=get_value(
            data,
            "smtp_username",
            "SMTP_USERNAME",
            smtp_email_from or "",
        ),
        smtp_password=(
            os.getenv("SMTP_PASSWORD")
            or os.getenv("GMAIL_APP_PASSWORD")
            or data.get("smtp_password")
        ),
        verification_code_expiration_hours=get_int_value(
            data,
            "verification_code_expiration_hours",
            "VERIFICATION_CODE_EXPIRATION_HOURS",
            6,
        ),
    )


email_config = load_email_config()