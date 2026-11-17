from abc import ABC, abstractmethod
from datetime import date, datetime

from fastapi import BackgroundTasks
from sqlalchemy.orm import Session

from tdservice.app.models.enums import (
    EstadoSolicitudActualizacionEnum,
    SexoEnum,
    TipoCuentaEnum,
    TipoDocumentoEnum,
    TipoPersonaEnum,
    TiposIdentificacionEnum,
)
from tdservice.app.schemas.request.identity_update import TipoPersonaIdentidadEnum
from tdservice.app.schemas.response.identity_update import (
    SolicitudActualizacionDetailSchema,
)


class IIdentityUpdateService(ABC):
    @abstractmethod
    def submit_actualizacion_cliente(
        self,
        db: Session,
        cliente_id: int,
        tipo_persona_identidad: TipoPersonaIdentidadEnum,
        numero_identificacion: str,
        documentos: dict[TipoDocumentoEnum, list],
        fecha_nacimiento: date | None = None,
        primer_nombre: str | None = None,
        segundo_nombre: str | None = None,
        apellido_paterno: str | None = None,
        apellido_materno: str | None = None,
        sexo: SexoEnum | None = None,
        fecha_constitucion: date | None = None,
        tipo_identificacion_representante: TiposIdentificacionEnum | None = None,
        numero_identificacion_representante: str | None = None,
        primer_nombre_representante: str | None = None,
        segundo_nombre_representante: str | None = None,
        apellido_paterno_representante: str | None = None,
        apellido_materno_representante: str | None = None,
        fecha_nacimiento_representante: date | None = None,
        sexo_representante: SexoEnum | None = None,
        background_tasks: BackgroundTasks | None = None,
    ) -> SolicitudActualizacionDetailSchema: ...

    @abstractmethod
    def submit_actualizacion_proveedor(
        self,
        db: Session,
        proveedor_id: int,
        pre_ruc: str | None,
        pre_cedula: str | None,
        documentos: dict[TipoDocumentoEnum, list],
        pre_razon_social: str | None = None,
        pre_fecha_inicio_actividad_comercial: date | None = None,
        pre_tipo_persona: TipoPersonaEnum | None = None,
        primer_nombre_representante: str | None = None,
        segundo_nombre_representante: str | None = None,
        apellido_paterno_representante: str | None = None,
        apellido_materno_representante: str | None = None,
        fecha_nacimiento_representante: date | None = None,
        sexo_representante: SexoEnum | None = None,
        cuenta_banco_id: int | None = None,
        cuenta_numero_cuenta: str | None = None,
        cuenta_tipo_cuenta: TipoCuentaEnum | None = None,
        cuenta_nombre_titular: str | None = None,
        cuenta_ci_ruc: str | None = None,
        cuenta_email: str | None = None,
    ) -> SolicitudActualizacionDetailSchema: ...

    @abstractmethod
    def submit_verificacion_cuenta(
        self,
        db: Session,
        proveedor_id: int,
        banco_id: int,
        numero_cuenta: str,
        tipo_cuenta: TipoCuentaEnum,
        nombre_titular: str,
        ci_ruc: str,
        documento_cert_bancario: list,
        email: str | None = None,
    ) -> SolicitudActualizacionDetailSchema: ...

    @abstractmethod
    def approve_solicitud(
        self,
        db: Session,
        solicitud_id: int,
        admin_usuario_id: int,
        background_tasks: BackgroundTasks | None = None,
    ) -> SolicitudActualizacionDetailSchema: ...

    @abstractmethod
    def reject_solicitud(
        self,
        db: Session,
        solicitud_id: int,
        admin_usuario_id: int,
        motivo_rechazo: str,
        background_tasks: BackgroundTasks | None = None,
    ) -> SolicitudActualizacionDetailSchema: ...

    @abstractmethod
    def get_pending_solicitudes(
        self, db: Session, skip: int = 0, limit: int = 50
    ) -> list[SolicitudActualizacionDetailSchema]: ...

    @abstractmethod
    def get_all_solicitudes(
        self,
        db: Session,
        estado: EstadoSolicitudActualizacionEnum | None = None,
        auto_aprobado: bool | None = None,
        skip: int = 0,
        limit: int = 50,
    ) -> list[SolicitudActualizacionDetailSchema]: ...

    @abstractmethod
    def get_solicitud_by_id(
        self, db: Session, solicitud_id: int
    ) -> SolicitudActualizacionDetailSchema: ...

    @abstractmethod
    def get_solicitudes_by_cliente(
        self, db: Session, cliente_id: int
    ) -> list[SolicitudActualizacionDetailSchema]: ...

    @abstractmethod
    def reenviar_correcciones_proveedor(
        self, db: Session, solicitud_id: int, proveedor_id: int,
        email: str, version: datetime, cambios: dict,
    ) -> None: ...

    def get_solicitudes_by_proveedor(
        self, db: Session, proveedor_id: int
    ) -> list[SolicitudActualizacionDetailSchema]: ...

    @abstractmethod
    def get_document_bytes(
        self, db: Session, solicitud_id: int, documento_id: int
    ) -> tuple[bytes, str, str]: ...
