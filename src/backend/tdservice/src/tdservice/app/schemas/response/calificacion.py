from datetime import datetime

from pydantic import BaseModel, ConfigDict

from tdservice.app.models.enums import RolUsuarioEnum
from tdservice.app.schemas.response.calificacion_app import CalificacionAppSchema


class CalificacionSchema(BaseModel):
    """Respuesta para una calificación entre usuarios."""

    model_config = ConfigDict(from_attributes=True)

    id: int
    evaluador_id: int
    evaluado_id: int
    transaccion_id: int | None = None
    puntuacion: int
    comentario: str | None = None
    tags: list[str] | None = None
    created_at: datetime
    updated_at: datetime


class CalificacionTransaccionStatusSchema(BaseModel):
    """Estado de calificación de una transacción para el usuario actual."""

    ya_calificada: bool


class CalificacionPromedioSchema(BaseModel):
    """Promedio y total de calificaciones recibidas por un usuario."""

    promedio: float
    total: int


class CalificacionTransaccionResponse(BaseModel):
    """Respuesta del flujo de calificación post-transacción."""

    transaccion_id: int
    evaluado_nombre: str
    evaluado_tipo: RolUsuarioEnum
    app: CalificacionAppSchema | None = None
    contraparte: CalificacionSchema
    # True cada N calificaciones a la contraparte que lleva el usuario (ver
    # CalificacionService._CALIFICACIONES_APP_CADA) — el frontend usa esto
    # para pedir, de forma esporádica, que también califique la app.
    debe_calificar_app: bool = False
    # False mientras la contraparte no califique: la app lo usa para explicar
    # por qué su calificación todavía no se ve publicada, en vez de dejar al
    # usuario pensando que no se guardó.
    revelada: bool = False
