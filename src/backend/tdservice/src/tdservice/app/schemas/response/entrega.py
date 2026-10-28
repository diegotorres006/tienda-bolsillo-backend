from datetime import datetime
from decimal import Decimal

from pydantic import BaseModel, ConfigDict


class EntregaResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    transaccion_id: int | None = None
    metodo_entrega: str
    estado_entrega: str
    nombre_receptor: str | None = None
    telefono_receptor: str | None = None
    costo_entrega: Decimal | None = None
    direccion_entrega: dict | None = None
    codigo_seguimiento: str | None = None
    codigo_confirmacion: str | None = None
    fecha_lista: datetime | None = None
    fecha_despacho: datetime | None = None
    fecha_entrega: datetime | None = None
    observaciones: str | None = None
    created_at: datetime | None = None
    updated_at: datetime | None = None
