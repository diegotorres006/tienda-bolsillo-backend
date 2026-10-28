from datetime import datetime

from pydantic import BaseModel, ConfigDict

from tdservice.app.models.enums import EstadoTelefonoEnum, TipoTelefonoEnum


class TelefonoSchema(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    tipo_telefono: TipoTelefonoEnum
    numero: str
    extension: str | None = None
    verificado: bool
    fecha_verificacion: datetime | None = None
    estado: EstadoTelefonoEnum


class PaginatedTelefonosResponse(BaseModel):
    items: list[TelefonoSchema]
    page: int
    limit: int
    total: int
    total_pages: int
