from pydantic import BaseModel, EmailStr, Field


class StoreMemberInviteRequest(BaseModel):
    """Invita a alguien a activar la cuenta delegada de un local."""

    email: EmailStr


class StoreMemberActivateRequest(BaseModel):
    """Activa una invitación pendiente, creando la cuenta delegada."""

    token: str = Field(..., min_length=1)
    password: str = Field(..., min_length=8, max_length=100)
    acepta_terminos: bool
    acepta_uso_datos: bool
