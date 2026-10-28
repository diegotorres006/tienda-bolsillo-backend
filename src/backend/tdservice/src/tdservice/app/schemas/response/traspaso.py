from datetime import datetime

from pydantic import BaseModel

from tdservice.app.models.enums import EstadoTraspasoEnum


class TraspasoSchema(BaseModel):
    """Un traslado de Solicitud entre locales de la misma red."""

    id: int
    solicitud_id: int
    solicitud_titulo: str
    oferta_id: int | None = None
    origen_local_id: int
    origen_local_nombre: str
    destino_local_id: int
    destino_local_nombre: str
    estado: EstadoTraspasoEnum
    es_automatico: bool
    expira_en: datetime
    resuelto_en: datetime | None = None
    created_at: datetime


class CadenaEscalamientoSchema(BaseModel):
    """Un eslabón de la cadena de escalamiento, en orden."""

    local_id: int
    local_nombre: str
    orden: int
