from datetime import datetime

from pydantic import BaseModel


class NotaInternaSchema(BaseModel):
    """Una nota del hilo interno de una Solicitud."""

    id: int
    solicitud_id: int
    usuario_id: int
    local_id: int | None = None
    autor_nombre: str
    mensaje: str
    created_at: datetime
