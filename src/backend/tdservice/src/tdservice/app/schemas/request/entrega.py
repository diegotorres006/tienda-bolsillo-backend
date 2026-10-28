
from pydantic import BaseModel, Field

from tdservice.app.models.enums import EstadoEntregaEnum, ResolucionDisputaEnum


class EntregaEstadoUpdateRequest(BaseModel):
    estado: EstadoEntregaEnum
    codigo_seguimiento: str | None = Field(None, max_length=500)
    observaciones: str | None = None


class EntregaConfirmRequest(BaseModel):
    codigo_confirmacion: str | None = Field(None, max_length=20)


class EntregaRegistroRequest(BaseModel):
    """Registro de la entrega por el proveedor.

    Con `codigo_confirmacion` la entrega queda probada; sin él hace falta
    explicar por qué no se pudo obtener, y queda como declaración.
    """

    codigo_confirmacion: str | None = Field(None, max_length=20)
    observaciones: str | None = None


class DisputaCreateRequest(BaseModel):
    motivo: str = Field(..., min_length=1, max_length=1000)


class DisputaResolucionRequest(BaseModel):
    a_favor: ResolucionDisputaEnum
    resolucion: str = Field(..., min_length=1, max_length=2000)
