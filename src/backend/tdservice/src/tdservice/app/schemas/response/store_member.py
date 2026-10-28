from datetime import datetime

from pydantic import BaseModel, ConfigDict


class StoreMemberInvitationSchema(BaseModel):
    """Invitación pendiente de activación para un local."""

    model_config = ConfigDict(from_attributes=True)

    id: int
    local_id: int
    email: str
    expires_at: datetime
    created_at: datetime


class StoreMemberSchema(BaseModel):
    """Cuenta delegada activa de un local."""

    usuario_id: int
    local_id: int
    email: str
    activo: bool


class StoreMemberStatusSchema(BaseModel):
    """Estado de gestión de miembro de un local: ninguno, invitado o activo."""

    local_id: int
    miembro: StoreMemberSchema | None = None
    invitacion: StoreMemberInvitationSchema | None = None


class StoreMemberResetPasswordResponse(BaseModel):
    """Código de restablecimiento para que el dueño se lo comparta al operador."""

    code: str
    expires_at: datetime
