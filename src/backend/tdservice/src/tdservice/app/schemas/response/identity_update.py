from datetime import date, datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict

from tdservice.app.models.enums import (
    EstadoDocumentoEnum,
    EstadoSolicitudActualizacionEnum,
    TipoDocumentoEnum,
)


class DocumentoStagingSchema(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    tipo_documento: TipoDocumentoEnum
    nombre_archivo: str
    mime_type: str
    orden: int
    estado: EstadoDocumentoEnum
    created_at: datetime


class SolicitudActualizacionSchema(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    cliente_id: int | None = None
    proveedor_id: int | None = None
    pre_tipo_identificacion: str | None = None
    pre_numero_identificacion: str | None = None
    pre_ruc: str | None = None
    pre_razon_social: str | None = None
    pre_fecha_nacimiento: date | None = None
    pre_primer_nombre: str | None = None
    pre_segundo_nombre: str | None = None
    pre_apellido_paterno: str | None = None
    pre_apellido_materno: str | None = None
    pre_sexo: str | None = None
    pre_fecha_constitucion: date | None = None
    pre_tipo_persona: str | None = None
    pre_es_extranjero: bool | None = None
    pre_tipo_identificacion_representante: str | None = None
    pre_numero_identificacion_representante: str | None = None
    pre_primer_nombre_representante: str | None = None
    pre_segundo_nombre_representante: str | None = None
    pre_apellido_paterno_representante: str | None = None
    pre_apellido_materno_representante: str | None = None
    pre_fecha_nacimiento_representante: date | None = None
    pre_sexo_representante: str | None = None
    estado: EstadoSolicitudActualizacionEnum
    auto_aprobado: bool = False
    es_registro_inicial: bool = False
    motivo_rechazo: str | None = None
    revisado_por: int | None = None
    fecha_revision: datetime | None = None
    created_at: datetime
    updated_at: datetime


class CampoCorreccionSchema(BaseModel):
    id: str
    etiqueta: str
    tipo: Literal["campo", "documento"]
    valorActual: str
    motivoObservacion: str


class CorreccionPendienteSchema(BaseModel):
    version: datetime
    campos: list[CampoCorreccionSchema]


class SolicitudActualizacionDetailSchema(SolicitudActualizacionSchema):
    """Versión extendida que incluye los documentos staging adjuntos."""
    documentos: list[DocumentoStagingSchema] = []
    correccion_pendiente: CorreccionPendienteSchema | None = None
<<<<<<< HEAD
=======
    historial: list[dict] = []
>>>>>>> c38899b21197de7c058099c65ab93661eecfa763
