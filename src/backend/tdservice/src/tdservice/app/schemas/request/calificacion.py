from pydantic import BaseModel, Field

from tdservice.app.models.enums import AspectoCalificacionEnum


class CalificacionUsuarioRequest(BaseModel):
    """Payload para calificar a la contraparte."""

    puntuacion: int = Field(
        ..., ge=1, le=5, description="Puntuación de 1 a 5 estrellas"
    )
    comentario: str | None = Field(
        None,
        max_length=1000,
        description="Comentario opcional sobre la contraparte",
    )
    tags: list[str] | None = Field(
        None,
        description="Tags rápidos de feedback (ej. 'Demoró más de lo esperado')",
    )


class CalificacionAppPayload(BaseModel):
    """Payload para calificar la app dentro del flujo compuesto."""

    puntuacion: int = Field(
        ..., ge=1, le=5, description="Puntuación de 1 a 5 estrellas"
    )
    comentario: str | None = Field(
        None,
        max_length=1000,
        description="Comentario opcional sobre la app",
    )
    tags: list[str] | None = Field(
        None,
        description="Tags rápidos de feedback sobre la app (ej. 'La app se cerró sin noticia previa')",
    )
    aspecto_evaluado: AspectoCalificacionEnum = Field(
        default=AspectoCalificacionEnum.EXPERIENCIA_GENERAL,
        description="Aspecto específico de la app a evaluar",
    )


class CalificacionTransaccionCreateRequest(BaseModel):
    """Payload para registrar la calificación de una transacción.

    La calificación de la app es independiente de este flujo (se pide de
    forma esporádica, no atada a una transacción puntual), por eso `app`
    es opcional: si no se envía, solo se registra la calificación de la
    contraparte.
    """

    transaccion_id: int = Field(..., gt=0, description="ID de la transacción")
    app: CalificacionAppPayload | None = None
    contraparte: CalificacionUsuarioRequest
