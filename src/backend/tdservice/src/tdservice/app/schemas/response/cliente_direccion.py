from datetime import datetime
from decimal import Decimal

from pydantic import BaseModel, ConfigDict


class ClienteDireccionSchema(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    cliente_id: int
    latitud: Decimal | None = None
    longitud: Decimal | None = None
    # Direcciones anteriores a la migración 078 llegan sin coordenada: la app
    # las muestra como "sin ubicar" y pide el mapa al usarlas en un pedido.
    tiene_ubicacion: bool = False
    provincia_id: int | None = None
    provincia_nombre: str = ""
    canton_id: int | None = None
    canton_nombre: str = ""
    parroquia_id: int | None = None
    parroquia_nombre: str | None = None
    calle_principal: str | None = None
    calle_secundaria: str | None = None
    numero_casa: str | None = None
    referencia: str
    es_principal: bool
    is_locked: bool = False
    created_at: datetime
    updated_at: datetime


class ClienteDireccionesListResponse(BaseModel):
    items: list[ClienteDireccionSchema]
    total: int
