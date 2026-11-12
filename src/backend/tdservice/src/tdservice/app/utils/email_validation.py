import os

from email_validator import EmailNotValidError, validate_email
from fastapi import HTTPException, status


def should_check_deliverability() -> bool:
    """Comprueba deliverability DNS/MX fuera de pruebas unitarias aisladas salvo override explícito."""
    explicit = os.getenv("EMAIL_CHECK_DELIVERABILITY")
    if explicit is not None and explicit.strip() != "":
        return explicit.strip().lower() in {"1", "true", "yes", "on"}
    env = (os.getenv("ENVIRONMENT") or os.getenv("ENV") or "").strip().lower()
    return env != "test"


def normalize_and_validate_email_deliverability(raw_email: str) -> str:
    """Valida sintaxis (y DNS MX cuando aplica) de forma uniforme entre Paso 1 y Paso 4."""
    try:
        valid = validate_email(
            raw_email,
            check_deliverability=should_check_deliverability(),
        )
        return valid.normalized.strip().lower()
    except EmailNotValidError as exc:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail=f"El correo electrónico no es válido o su dominio no acepta mensajes: {exc!s}",
        ) from exc
