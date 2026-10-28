from datetime import datetime

from pydantic import BaseModel, ConfigDict

from tdservice.app.models.enums import AspectoCalificacionEnum


class CalificacionAppSchema(BaseModel):
    """
    Schema para respuesta de una calificación de la app.
    """

    model_config = ConfigDict(from_attributes=True)

    id: int
    usuario_id: int
    transaccion_id: int | None = None
    puntuacion: int
    comentario: str | None = None
    tags: list[str] | None = None
    aspecto_evaluado: AspectoCalificacionEnum
    created_at: datetime


class CalificacionAppListSchema(BaseModel):
    """
    Schema simplificado para listar calificaciones.
    """

    model_config = ConfigDict(from_attributes=True)

    id: int
    usuario_id: int
    puntuacion: int
    comentario: str | None = None
    tags: list[str] | None = None
    aspecto_evaluado: AspectoCalificacionEnum
    created_at: datetime


class PaginatedCalificacionesResponse(BaseModel):
    """
    Schema para respuesta paginada de calificaciones.
    """

    items: list[CalificacionAppListSchema]
    page: int
    limit: int
    total: int
    total_pages: int
