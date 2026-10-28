from datetime import timedelta

from tdservice.app.core.email_config import EmailConfig, email_config

# Single source of truth for verification expiry; default comes from EmailConfig
DEFAULT_VERIFICATION_EXPIRATION_HOURS = EmailConfig.model_fields[
    "verification_code_expiration_hours"
].default

def _safe_int(value, default):
    try:
        return int(value)
    except (TypeError, ValueError):
        return default

def get_verification_expiration_hours() -> int:
    """Returns configured verification code lifetime in hours with sane default."""
    configured = _safe_int(email_config.verification_code_expiration_hours, None)
    fallback = _safe_int(DEFAULT_VERIFICATION_EXPIRATION_HOURS, 6)
    return configured if configured is not None else fallback

def get_verification_expiration_delta() -> timedelta:
    """Timedelta for verification code lifetime."""
    return timedelta(hours=get_verification_expiration_hours())

def get_verification_expiration_minutes() -> int:
    """Verification code lifetime in whole minutes (floor)."""
    return int(get_verification_expiration_delta().total_seconds() // 60)
