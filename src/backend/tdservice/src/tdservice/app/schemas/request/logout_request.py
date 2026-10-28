from uuid import UUID

from pydantic import BaseModel


class LogoutRequest(BaseModel):
    refresh_token: str
    # Instalación que cierra sesión -- si se manda, además de revocar el
    # refresh token se desactiva la asociación cuenta-dispositivo (ver
    # FireCloudMessagingService.desactivar_cuenta_dispositivo) para que
    # deje de recibir push en este dispositivo. Opcional por compatibilidad
    # con clientes que todavía no lo mandan.
    device_id: UUID | None = None
