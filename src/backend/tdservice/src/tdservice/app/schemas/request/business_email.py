import re

from pydantic import BaseModel, EmailStr, Field, field_validator

from tdservice.app.schemas.request.usuario import UsuarioCreateRequest

_ECUADOR_MOBILE_RE = re.compile(r"09\d{8}")
_HEX_CODE_RE = re.compile(r"[0-9a-f]{6}")


class BusinessEmailRequestPayload(BaseModel):
    """Solicitud para enviar o reenviar el código de validación temprana de correo de negocio."""

    usuario: UsuarioCreateRequest
    telefono: str = Field(..., min_length=10, max_length=15)
    challenge: str | None = Field(default=None, max_length=256)

    @field_validator("telefono")
    @classmethod
    def _validate_telefono(cls, value: str) -> str:
        normalized = value.strip()
        if not _ECUADOR_MOBILE_RE.fullmatch(normalized):
            raise ValueError(
                "El teléfono de contacto debe tener 10 dígitos y comenzar con 09."
            )
        return normalized

    @field_validator("challenge")
    @classmethod
    def _normalize_challenge(cls, value: str | None) -> str | None:
        if value is None:
            return None
        stripped = value.strip()
        return stripped or None


class BusinessEmailVerifyRequest(BaseModel):
    """Solicitud para validar el código de 6 dígitos/hex enviado al correo de negocio."""

    email: EmailStr
    challenge: str = Field(..., min_length=40, max_length=256)
    code: str = Field(..., min_length=6, max_length=6)

    @field_validator("challenge")
    @classmethod
    def _strip_challenge(cls, value: str) -> str:
        stripped = value.strip()
        if len(stripped) < 40:
            raise ValueError("El desafío de verificación es inválido.")
        return stripped

    @field_validator("code")
    @classmethod
    def _validate_code(cls, value: str) -> str:
        normalized = value.strip().lower()
        if not _HEX_CODE_RE.fullmatch(normalized):
            raise ValueError("El código debe tener 6 caracteres hexadecimales.")
        return normalized
