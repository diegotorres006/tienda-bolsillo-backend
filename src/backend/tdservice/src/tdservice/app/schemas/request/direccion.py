from decimal import Decimal

from pydantic import BaseModel, Field, model_validator

from tdservice.app.models.enums import (
    EstadoDireccionEnum,
    TipoDireccionEnum,
)

# Un local o un domicilio fiscal se registra una sola vez y no se mueve: ahí
# la división territorial sí se pide y se valida. Una dirección de ENTREGA es
# un punto en el mapa del cliente y la deriva el reverse geocoding.
_TIPOS_CON_DPA_OBLIGATORIO = {
    TipoDireccionEnum.LOCAL_PRINCIPAL,
    TipoDireccionEnum.LOCAL_SUCURSAL,
    TipoDireccionEnum.DOMICILIO_SRI,
}


class DireccionCreateSchema(BaseModel):
    """Schema para crear una dirección."""

    cliente_id: int | None = None
    proveedor_id: int | None = None
    local_proveedor_id: int | None = None
    partner_id: int | None = None

    tipo_direccion: TipoDireccionEnum
    provincia_id: int | None = None
    canton_id: int | None = None
    parroquia_id: int | None = None
    zona: str | None = Field(None, max_length=100)
    barrio: str | None = Field(None, max_length=100)
    sector: str | None = Field(None, max_length=100)
    lotizacion: str | None = Field(None, max_length=100)
    edificio: str | None = Field(None, max_length=100)
    avenida_principal: str | None = Field(None, max_length=150)
    avenida_secundaria: str | None = Field(None, max_length=150)
    numero_casa: str | None = Field(None, max_length=20)
    referencia: str
    detalles: str | None = None
    latitud: Decimal
    longitud: Decimal
    coordenada_google_maps: str | None = None
    es_principal: bool = False

    @model_validator(mode="after")
    def _exigir_dpa_en_ubicaciones_fijas(self):
        if self.tipo_direccion in _TIPOS_CON_DPA_OBLIGATORIO and not all(
            (self.provincia_id, self.canton_id, self.parroquia_id)
        ):
            raise ValueError(
                "Provincia, cantón y parroquia son obligatorios para esta dirección"
            )
        return self


class DireccionUpdateRequest(BaseModel):
    """Schema para actualizar una dirección."""

    cliente_id: int | None = None
    proveedor_id: int | None = None
    local_proveedor_id: int | None = None
    partner_id: int | None = None

    tipo_direccion: TipoDireccionEnum | None = None
    provincia_id: int | None = None
    canton_id: int | None = None
    parroquia_id: int | None = None
    zona: str | None = Field(None, max_length=100)
    barrio: str | None = Field(None, max_length=100)
    sector: str | None = Field(None, max_length=100)
    lotizacion: str | None = Field(None, max_length=100)
    edificio: str | None = Field(None, max_length=100)
    avenida_principal: str | None = Field(None, max_length=150)
    avenida_secundaria: str | None = Field(None, max_length=150)
    numero_casa: str | None = Field(None, max_length=20)
    referencia: str | None = None
    detalles: str | None = None
    latitud: Decimal | None = None
    longitud: Decimal | None = None
    coordenada_google_maps: str | None = None
    es_principal: bool | None = None
    estado: EstadoDireccionEnum | None = None


class DireccionFilterRequest(BaseModel):
    """Schema para filtros de búsqueda de direcciones."""

    cliente_id: int | None = None
    proveedor_id: int | None = None
    local_proveedor_id: int | None = None
    tipo_direccion: TipoDireccionEnum | None = None
    estado: EstadoDireccionEnum | None = None
    es_principal: bool | None = None
