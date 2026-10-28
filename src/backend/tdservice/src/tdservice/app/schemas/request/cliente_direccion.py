from decimal import Decimal

from pydantic import BaseModel, Field, field_validator, model_validator

from tdservice.app.utils.referencia_entrega import (
    MAX_LONGITUD_REFERENCIA,
    validar_referencia_entrega,
)


class ClienteDireccionCreateRequest(BaseModel):
    """Dirección de la libreta del cliente.

    El cliente marca el punto en el mapa; provincia, cantón y parroquia no
    se piden porque la coordenada ya las determina (se derivan después por
    reverse geocoding). Las calles son detalle opcional; la referencia no.
    """

    latitud: Decimal = Field(..., ge=-90, le=90)
    longitud: Decimal = Field(..., ge=-180, le=180)
    referencia: str = Field(..., max_length=MAX_LONGITUD_REFERENCIA)
    calle_principal: str | None = Field(default=None, max_length=150)
    calle_secundaria: str | None = Field(default=None, max_length=150)
    numero_casa: str | None = Field(default=None, max_length=20)
    es_principal: bool = Field(default=False)

    @field_validator("referencia")
    @classmethod
    def _validar_referencia(cls, v: str) -> str:
        return validar_referencia_entrega(v)


class ClienteDireccionUpdateRequest(BaseModel):
    latitud: Decimal | None = Field(default=None, ge=-90, le=90)
    longitud: Decimal | None = Field(default=None, ge=-180, le=180)
    referencia: str | None = Field(default=None, max_length=MAX_LONGITUD_REFERENCIA)
    calle_principal: str | None = Field(default=None, max_length=150)
    calle_secundaria: str | None = Field(default=None, max_length=150)
    numero_casa: str | None = Field(default=None, max_length=20)
    es_principal: bool | None = None

    @field_validator("referencia")
    @classmethod
    def _validar_referencia(cls, v: str | None) -> str | None:
        return validar_referencia_entrega(v) if v is not None else None

    @model_validator(mode="after")
    def _coordenada_completa(self):
        if (self.latitud is None) != (self.longitud is None):
            raise ValueError("Latitud y longitud deben actualizarse juntas")
        return self
