from pydantic import BaseModel, Field

from tdservice.app.models.enums import AspectoCalificacionEnum


class CalificacionAppCreateRequest(BaseModel):
    """
    Schema para crear una nueva calificación de la app.
    """

    transaccion_id: int | None = Field(
        None, description="ID de la transacción relacionada (opcional)"
    )
    puntuacion: int = Field(
        ..., ge=1, le=5, description="Puntuación de 1 a 5 estrellas"
    )
    comentario: str | None = Field(
        None, max_length=1000, description="Comentario del usuario (opcional)"
    )
    tags: list[str] | None = Field(
        None, description="Tags rápidos de feedback sobre la app (opcional)"
    )
    aspecto_evaluado: AspectoCalificacionEnum = Field(
        default=AspectoCalificacionEnum.EXPERIENCIA_GENERAL,
        description="Aspecto de la app a evaluar",
    )


class CalificacionAppUpdateRequest(BaseModel):
    """
    Schema para actualizar una calificación existente.
    """

    puntuacion: int | None = Field(
        None, ge=1, le=5, description="Nueva puntuación de 1 a 5 estrellas"
    )
    comentario: str | None = Field(
        None, max_length=1000, description="Nuevo comentario (opcional)"
    )
    aspecto_evaluado: AspectoCalificacionEnum | None = Field(
        None, description="Nuevo aspecto evaluado"
    )
