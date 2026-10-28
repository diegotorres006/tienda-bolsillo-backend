from datetime import datetime

from pydantic import BaseModel, ConfigDict

from tdservice.app.models.enums import EstadoLocalEnum, TipoLocalEnum


class StoreSchema(BaseModel):
    """Schema de respuesta para un store de proveedor (solo IDs de relaciones)."""

    model_config = ConfigDict(from_attributes=True)

    id: int
    proveedor_id: int
    matriz_id: int | None = None
    tipo_local: TipoLocalEnum
    codigo_local: str
    nombre_local: str | None = None
    activo_recibir_solicitudes: bool
    estado: EstadoLocalEnum
    direccion_id: int | None = None
    created_at: datetime
    updated_at: datetime


class PaginatedStoresResponse(BaseModel):
    """Schema para respuesta paginada de stores."""

    items: list[StoreSchema]
    page: int
    limit: int
    total: int
    total_pages: int

