from datetime import date, datetime
from uuid import UUID

from pydantic import BaseModel, ConfigDict

from tdservice.app.models.enums import (
    EstadoClienteEnum,
    NivelRegistroClienteEnum,
    SexoEnum,
    TipoPersonaEnum,
    TiposIdentificacionEnum,
)


class ClienteSchema(BaseModel):
    """
    Schema de cliente para respuestas completas (perfil del usuario autenticado).
    Incluye todos los datos sensibles y IDs de relaciones.
    """

    model_config = ConfigDict(from_attributes=True)

    id: int
    tipo_persona: TipoPersonaEnum
    es_extranjero: bool
    tipo_identificacion: TiposIdentificacionEnum | None = None
    numero_identificacion: str | None = None
    codigo_cliente: str
    primer_nombre: str | None = None
    segundo_nombre: str | None = None
    apellido_paterno: str | None = None
    apellido_materno: str | None = None
    fecha_nacimiento: date | None = None
    fecha_constitucion: date | None = None
    sexo: SexoEnum | None = None
    edad: int | None = None
    estado: EstadoClienteEnum
    nivel_registro: NivelRegistroClienteEnum
    foto_perfil_id: UUID | None = None
    created_at: datetime
    updated_at: datetime
    telefono_ids: list[int] = []
    direccion_ids: list[int] = []

    # Representante legal (solo para tipo_persona == 'J')
    tipo_identificacion_representante: str | None = None
    numero_identificacion_representante: str | None = None
    primer_nombre_representante: str | None = None
    segundo_nombre_representante: str | None = None
    apellido_paterno_representante: str | None = None
    apellido_materno_representante: str | None = None
    fecha_nacimiento_representante: date | None = None
    sexo_representante: str | None = None


class ClientePublicSchema(BaseModel):
    """
    Schema de cliente para respuestas públicas
    Excluye datos sensibles: numero_identificacion (cedula/pasaporte), telefono_ids.
    """

    model_config = ConfigDict(from_attributes=True)

    id: int
    tipo_persona: TipoPersonaEnum
    es_extranjero: bool
    codigo_cliente: str
    primer_nombre: str | None = None
    segundo_nombre: str | None = None
    apellido_paterno: str | None = None
    apellido_materno: str | None = None
    fecha_nacimiento: date | None = None
    fecha_constitucion: date | None = None
    sexo: SexoEnum | None = None
    edad: int | None = None
    estado: EstadoClienteEnum
    foto_perfil_id: UUID | None = None
    created_at: datetime
    updated_at: datetime
    # IDs de relaciones (sin telefono_ids por privacidad)
    direccion_ids: list[int] = []
