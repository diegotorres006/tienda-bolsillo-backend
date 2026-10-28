import re
from enum import Enum

from pydantic import BaseModel, field_validator

from tdservice.app.models.enums import TipoPersonaEnum, TiposIdentificacionEnum


class TipoPersonaIdentidadEnum(str, Enum):
    """
    Elección de tipo de persona que el cliente hace en Nivel 1. No es un tipo
    de columna en BD -- el servicio la traduce a la tripleta real
    (tipo_persona, es_extranjero, tipo_identificacion) vía DERIVE_TIPO_PERSONA
    de abajo. El cliente nunca manda esa tripleta directamente: solo elige
    una de estas 4 opciones y el servidor decide qué implica cada una.
    """
    NATURAL = "NATURAL"
    JURIDICA = "JURIDICA"
    EXTRANJERO_NO_NACIONALIZADO = "EXTRANJERO_NO_NACIONALIZADO"
    EXTRANJERO_NACIONALIZADO = "EXTRANJERO_NACIONALIZADO"


# (tipo_persona, es_extranjero, tipo_identificacion) para cada elección.
# Extranjero nacionalizado usa CEDULA: el Registro Civil emite una cédula
# real (mismo algoritmo de validación) a la persona naturalizada.
DERIVE_TIPO_PERSONA: dict[TipoPersonaIdentidadEnum, tuple[TipoPersonaEnum, bool, TiposIdentificacionEnum]] = {
    TipoPersonaIdentidadEnum.NATURAL: (TipoPersonaEnum.N, False, TiposIdentificacionEnum.CEDULA),
    TipoPersonaIdentidadEnum.JURIDICA: (TipoPersonaEnum.J, False, TiposIdentificacionEnum.RUC),
    TipoPersonaIdentidadEnum.EXTRANJERO_NO_NACIONALIZADO: (TipoPersonaEnum.N, True, TiposIdentificacionEnum.PASAPORTE),
    TipoPersonaIdentidadEnum.EXTRANJERO_NACIONALIZADO: (TipoPersonaEnum.N, True, TiposIdentificacionEnum.CEDULA),
}


class ClienteIdentityUpdateRequest(BaseModel):
    """
    Datos de identidad propuestos para un Cliente.
    Viajan junto con los documentos en la misma petición multipart.
    """
    tipo_identificacion: TiposIdentificacionEnum
    numero_identificacion: str

    @field_validator("numero_identificacion")
    @classmethod
    def validar_numero_identificacion(cls, v: str, info) -> str:
        v = v.strip()
        if not v:
            raise ValueError("El número de identificación no puede estar vacío")
        if not re.fullmatch(r"[A-Z0-9\-]{4,20}", v, re.IGNORECASE):
            raise ValueError("Número de identificación con formato inválido (4-20 caracteres alfanuméricos)")
        return v.upper()


class ProveedorIdentityUpdateRequest(BaseModel):
    """
    Datos de identidad propuestos para un Proveedor.
    Al menos uno de los campos debe venir no nulo.
    """
    pre_ruc: str | None = None
    pre_cedula: str | None = None

    @field_validator("pre_ruc")
    @classmethod
    def validar_ruc(cls, v: str | None) -> str | None:
        if v is None:
            return v
        v = v.strip()
        if not re.fullmatch(r"\d{13}", v):
            raise ValueError("El RUC debe tener exactamente 13 dígitos numéricos")
        return v

    @field_validator("pre_cedula")
    @classmethod
    def validar_cedula(cls, v: str | None) -> str | None:
        if v is None:
            return v
        v = v.strip()
        if not re.fullmatch(r"\d{10}", v):
            raise ValueError("La cédula debe tener exactamente 10 dígitos numéricos")
        return v


class RechazarSolicitudRequest(BaseModel):
    motivo_rechazo: str

    @field_validator("motivo_rechazo")
    @classmethod
    def validar_motivo(cls, v: str) -> str:
        v = v.strip()
        if len(v) < 10:
            raise ValueError("El motivo de rechazo debe tener al menos 10 caracteres")
        return v
