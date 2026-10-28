from pydantic import BaseModel, Field

from tdservice.app.models.enums import (
    EstadoTelefonoEnum,
    TipoTelefonoEnum,
)


class TelefonoCreateSchema(BaseModel):
    cliente_id: int | None = None
    proveedor_id: int | None = None
    local_proveedor_id: int | None = None
    partner_id: int | None = None

    tipo_telefono: TipoTelefonoEnum
    numero: str = Field(..., max_length=20)
    extension: str | None = Field(None, max_length=10)
    verificado: bool = False


class TelefonoUpdateRequest(BaseModel):
    tipo_telefono: TipoTelefonoEnum | None = None
    numero: str | None = Field(None, max_length=20)
    extension: str | None = Field(None, max_length=10)
    verificado: bool | None = None
    estado: EstadoTelefonoEnum | None = None


class TelefonoFilterRequest(BaseModel):
    cliente_id: int | None = None
    proveedor_id: int | None = None
    local_proveedor_id: int | None = None
    tipo_telefono: TipoTelefonoEnum | None = None
    estado: EstadoTelefonoEnum | None = None
    verificado: bool | None = None
