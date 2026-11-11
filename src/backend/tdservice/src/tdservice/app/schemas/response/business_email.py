from pydantic import BaseModel


class BusinessEmailRequestResponse(BaseModel):
    """Respuesta tras enviar el código de validación temprana de correo de negocio."""

    email: str
    challenge: str
    expires_in_minutes: int


class BusinessEmailVerifyResponse(BaseModel):
    """Respuesta tras validar el código de verificación previo al wizard."""

    verification_proof: str
    expires_in: int
