from datetime import date

from pydantic import BaseModel, Field, field_validator, model_validator

from tdservice.app.models.enums import (
    SexoEnum,
    TipoPersonaEnum,
    TiposIdentificacionEnum,
)
from tdservice.app.schemas.request.direccion import DireccionCreateSchema
from tdservice.app.schemas.request.telefono import TelefonoCreateSchema
from tdservice.app.schemas.request.transaccion import CuentaCreateRequest
from tdservice.app.schemas.request.usuario import UsuarioCreateRequest


def _calculate_age(birth_date: date, reference: date | None = None) -> int:
    today = reference or date.today()
    age = today.year - birth_date.year
    if (today.month, today.day) < (birth_date.month, birth_date.day):
        age -= 1
    return age


def _validate_age_range(
    value: date | None,
    minimum_age: int,
    maximum_age: int,
    label: str,
) -> date | None:
    if value is None:
        return value
    age = _calculate_age(value)
    if age < minimum_age or age > maximum_age:
        raise ValueError(
            f"La edad para {label} debe estar entre {minimum_age} y {maximum_age} años."
        )
    return value


class ClienteSignupRequest(BaseModel):
    """Schema para el registro de un nuevo cliente con usuario."""

    usuario: UsuarioCreateRequest

    # Registro Nivel 0: sin identificación todavía (se completa en Nivel 1
    # vía /identity-updates/customer/{id}). tipo_persona por defecto Natural
    # porque el flujo por niveles solo cubre persona natural; el registro
    # de persona jurídica sigue existiendo tal cual con este mismo schema
    # para no romper esa capacidad, simplemente no se usa desde la UI N0.
    tipo_persona: TipoPersonaEnum = TipoPersonaEnum.N
    es_extranjero: bool = False
    tipo_identificacion: TiposIdentificacionEnum | None = None
    numero_identificacion: str | None = Field(None, max_length=20)
    # Optional para el registro Nivel 0 por niveles: nombre/apellido se
    # piden en Nivel 1 (Natural/Extranjero) o se derivan del representante
    # legal (Jurídica) -- ver identity_update_service.py.
    primer_nombre: str = Field("", max_length=100)
    segundo_nombre: str = Field("", max_length=30)
    apellido_paterno: str = Field("", max_length=30)
    apellido_materno: str = Field("", max_length=30)
    fecha_nacimiento: date | None = None
    sexo: SexoEnum | None = None

    foto_perfil_base64: str | None = None

    telefonos: list[TelefonoCreateSchema] = []
    direcciones: list[DireccionCreateSchema] = []

    cuentas: list[CuentaCreateRequest] = []

    # Representante legal (obligatorio cuando tipo_persona == 'J')
    tipo_identificacion_representante: TiposIdentificacionEnum | None = None
    numero_identificacion_representante: str | None = Field(None, max_length=20)
    primer_nombre_representante: str | None = Field(None, max_length=50)
    segundo_nombre_representante: str | None = Field(None, max_length=50)
    apellido_paterno_representante: str | None = Field(None, max_length=50)
    apellido_materno_representante: str | None = Field(None, max_length=50)
    fecha_nacimiento_representante: date | None = None
    sexo_representante: SexoEnum | None = None

    @field_validator(
        "numero_identificacion", "numero_identificacion_representante"
    )
    @classmethod
    def normalize_numero_identificacion(cls, value: str | None) -> str | None:
        # Mismo criterio que /identity-updates/customer/{id} (Nivel 1): sin
        # esta normalización, el mismo documento con distinta capitalización
        # ("ab123456" vs "AB123456") pasaba el chequeo de unicidad como si
        # fueran identidades distintas.
        return value.strip().upper() if value else value

    @field_validator("fecha_nacimiento")
    @classmethod
    def validate_fecha_nacimiento(cls, value: date | None) -> date | None:
        return _validate_age_range(value, 16, 80, "registro de cliente")

    @field_validator("fecha_nacimiento_representante")
    @classmethod
    def validate_fecha_nacimiento_representante(cls, value: date | None) -> date | None:
        return _validate_age_range(value, 18, 80, "representante legal")

    @model_validator(mode="after")
    def validate_juridica_rules(self) -> "ClienteSignupRequest":
        if self.tipo_persona == TipoPersonaEnum.J:
            if self.tipo_identificacion != TiposIdentificacionEnum.RUC:
                raise ValueError(
                    "Las personas jurídicas deben registrarse con RUC. "
                    "Cambia el tipo de identificación a RUC."
                )
            missing = [
                field for field, val in {
                    "primer_nombre_representante": self.primer_nombre_representante,
                    "apellido_paterno_representante": self.apellido_paterno_representante,
                    "tipo_identificacion_representante": self.tipo_identificacion_representante,
                    "numero_identificacion_representante": self.numero_identificacion_representante,
                }.items()
                if not val or (isinstance(val, str) and not val.strip())
            ]
            if missing:
                raise ValueError(
                    f"Para persona jurídica se requieren datos del representante legal: {', '.join(missing)}"
                )
        return self

# No hay ClienteUpdateRequest acá a propósito: todos los datos de perfil
# (nombre, sexo, fecha de nacimiento, fecha de constitución, tipo_persona,
# es_extranjero) están respaldados por el documento que aprueba un admin
# en Nivel 1 y solo se cambian vía identity_update_service
# (POST /identity-updates/customer/{id}) -- permitir editarlos aquí
# directamente sería una puerta trasera que evita esa verificación.
