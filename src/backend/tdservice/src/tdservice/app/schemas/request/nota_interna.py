from pydantic import BaseModel, Field


class NotaInternaCreateRequest(BaseModel):
    """Nota interna nueva en el hilo de una Solicitud."""

    mensaje: str = Field(..., min_length=1, max_length=1000)
