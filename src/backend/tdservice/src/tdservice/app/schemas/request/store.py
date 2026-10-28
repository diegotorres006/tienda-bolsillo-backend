from pydantic import BaseModel, Field

from tdservice.app.models.enums import EstadoLocalEnum, TipoLocalEnum


class StoreCreateRequest(BaseModel):
    """Schema para crear un store de proveedor."""

    matriz_id: int | None = None
    tipo_local: TipoLocalEnum
    nombre_local: str | None = Field(None, max_length=100)
    activo_recibir_solicitudes: bool = True


class StoreUpdateRequest(BaseModel):
    """Schema para actualizar un store de proveedor."""

    matriz_id: int | None = None
    tipo_local: TipoLocalEnum | None = None
    nombre_local: str | None = Field(None, max_length=100)
    activo_recibir_solicitudes: bool | None = None
    estado: EstadoLocalEnum | None = None


class StoreFilterRequest(BaseModel):
    """Schema para filtros de búsqueda de stores."""

    proveedor_id: int | None = None
    matriz_id: int | None = None
    tipo_local: TipoLocalEnum | None = None
    estado: EstadoLocalEnum | None = None
    activo_recibir_solicitudes: bool | None = None

