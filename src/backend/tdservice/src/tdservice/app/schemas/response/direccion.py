from datetime import datetime
from decimal import Decimal

from pydantic import BaseModel, ConfigDict

from tdservice.app.models.enums import (
    EstadoCatalogoGeograficoEnum,
    EstadoDireccionEnum,
    TipoDireccionEnum,
)


class ProvinciaSchema(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    nombre: str
    estado: EstadoCatalogoGeograficoEnum
    created_at: datetime
    updated_at: datetime


class CantonSchema(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    nombre: str
    estado: EstadoCatalogoGeograficoEnum
    created_at: datetime
    updated_at: datetime


class ParroquiaSchema(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    nombre: str
    estado: EstadoCatalogoGeograficoEnum
    created_at: datetime
    updated_at: datetime


class DireccionSchema(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    local_proveedor_id: int | None = None
    tipo_direccion: TipoDireccionEnum
    zona: str | None = None
    barrio: str | None = None
    sector: str | None = None
    lotizacion: str | None = None
    edificio: str | None = None
    avenida_principal: str | None = None
    avenida_secundaria: str | None = None
    numero_casa: str | None = None
    # Nullable desde el registro de proveedor por niveles (migración 096):
    # el pin mínimo de Nivel 0 no captura referencia todavía.
    referencia: str | None = None
    detalles: str | None = None
    latitud: Decimal
    longitud: Decimal
    coordenada_google_maps: str | None = None
    es_principal: bool
    estado: EstadoDireccionEnum
    provincia: ProvinciaSchema | None = None
    canton: CantonSchema | None = None
    parroquia: ParroquiaSchema | None = None


class PaginatedDireccionesResponse(BaseModel):
    items: list[DireccionSchema]
    page: int
    limit: int
    total: int
    total_pages: int
