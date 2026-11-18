"""
Servicio de actualización diferida de documentos de identidad.

Flujo:
  1. El usuario envía nuevos datos de identidad + documentos → quedan en staging (PENDIENTE).
  2. El administrador revisa la solicitud y aprueba o rechaza.
  3. Si aprueba: los datos staging se mueven a los campos principales y los documentos
     staging reemplazan a los anteriores.
  4. Si rechaza: los documentos staging se eliminan y la solicitud queda en RECHAZADO.

Regla de unicidad (multi-perfil):
  - Un mismo número de identificación puede existir UNA VEZ en clientes y UNA VEZ en proveedores.
  - No puede existir dos veces dentro del mismo tipo de perfil.
"""
import json
import logging
<<<<<<< HEAD
=======
import hashlib
from tdservice.app.services.business_email_outbox import enqueue_business_email
>>>>>>> c38899b21197de7c058099c65ab93661eecfa763
from uuid import uuid4
from datetime import date, datetime
from tdservice.app.utils.activity_date import validate_activity_date

from fastapi import BackgroundTasks, HTTPException, status
from sqlalchemy import text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from tdservice.app.core.events import NotificationDispatchEvent, event_bus
from tdservice.app.core.exceptions import (
    DatabaseError,
    FileTooLargeError,
    InvalidFileTypeError,
    InvalidIdentificationNumberError,
    InvalidSolicitudStateError,
    MissingRequiredDocumentsError,
    PendingIdentityUpdateError,
    SolicitudNotFoundError,
)
from tdservice.app.models.Cliente import Cliente
from tdservice.app.models.Cuenta import Cuenta
from tdservice.app.models.Documento import Documento
from tdservice.app.models.enums import (
    EstadoCuentaEnum,
    EstadoDocumentoEnum,
    EstadoProveedorEnum,
    EstadoSolicitudActualizacionEnum,
    NivelRegistroClienteEnum,
    SexoEnum,
    TipoCuentaEnum,
    TipoDocumentoEnum,
    TipoPersonaEnum,
    TiposIdentificacionEnum,
)
from tdservice.app.models.Proveedor import Proveedor
from tdservice.app.models.SolicitudActualizacion import SolicitudActualizacionIdentidad
from tdservice.app.repository import banco_repository, cuenta_repository
from tdservice.app.schemas.request.identity_update import (
    DERIVE_TIPO_PERSONA,
    TipoPersonaIdentidadEnum,
)
from tdservice.app.schemas.response.identity_update import (
    CorreccionPendienteSchema,
    DocumentoStagingSchema,
    SolicitudActualizacionDetailSchema,
    SolicitudActualizacionSchema,
)
from tdservice.app.services.identity_validation_provider import (
    ManualIdentityValidationProvider,
)
from tdservice.app.services.interfaces.identity_update_service import (
    IIdentityUpdateService,
)
from tdservice.app.services.interfaces.identity_validation_provider import (
    IIdentityValidationProvider,
)
from tdservice.app.utils.files import read_document_file_bytes, validate_document_file
from tdservice.app.utils.identification import get_natural_person_ruc_variant, validate
from tdservice.app.utils.proveedor_documents import required_documents_for_provider

logger = logging.getLogger(__name__)

# El flujo atómico legado (email_pre_verification_service.py) exige estos
# mismos topes por tipo de documento; Nivel 1 solo comprobaba presencia
# (missing = required - documentos.keys()), sin límite superior, así que un
# proveedor podía subir cualquier cantidad de fotos del local sin que nada
# lo impidiera ni en front ni en back.
_MAX_DOCUMENTOS_POR_TIPO_PROVEEDOR = {
    TipoDocumentoEnum.RUC_DOC: 3,
    TipoDocumentoEnum.COPIA_CEDULA: 2,
    TipoDocumentoEnum.CERT_BANCARIO: 1,
    TipoDocumentoEnum.FOTOS_ESTABLECIMIENTO: 4,
    TipoDocumentoEnum.NOMBRAMIENTO_REPRESENTANTE: 1,
}


def _validate_fecha_nacimiento(value: date | None) -> date | None:
    """Misma regla de edad (16-80) que usa el registro Nivel 0
    (schemas/request/cliente.py::_validate_age_range) -- no vale la pena
    extraer un módulo compartido solo para esta validación puntual."""
    if value is None:
        return value
    today = date.today()
    age = today.year - value.year
    if (today.month, today.day) < (value.month, value.day):
        age -= 1
    if age < 16 or age > 80:
        raise HTTPException(
            status_code=400,
            detail="La edad para registro de cliente debe estar entre 16 y 80 años.",
        )
    return value


def _validate_fecha_nacimiento_representante(value: date | None) -> date | None:
    """Misma regla (18-80) que usa el registro atómico legado
    (schemas/request/cliente.py::validate_fecha_nacimiento_representante)."""
    if value is None:
        return value
    today = date.today()
    age = today.year - value.year
    if (today.month, today.day) < (value.month, value.day):
        age -= 1
    if age < 18 or age > 80:
        raise HTTPException(
            status_code=400,
            detail="La edad del representante legal debe estar entre 18 y 80 años.",
        )
    return value


def _validate_fecha_constitucion(value: date | None) -> date | None:
    """Una empresa no puede haberse constituido en el futuro."""
    if value is None:
        return value
    if value > date.today():
        raise HTTPException(
            status_code=400,
            detail="La fecha de constitución no puede ser futura.",
        )
    return value


def _required_documents_for_cliente(tipo_persona: TipoPersonaEnum) -> set[TipoDocumentoEnum]:
    """Análogo a signup_service.py::_required_documents_for_customer, pero sin
    CERT_BANCARIO -- Nivel 1 es solo verificación de identidad, no toca
    cuentas bancarias."""
    if tipo_persona == TipoPersonaEnum.J:
        return {TipoDocumentoEnum.RUC_DOC, TipoDocumentoEnum.COPIA_CEDULA}
    return {TipoDocumentoEnum.COPIA_CEDULA}


class IdentityUpdateService(IIdentityUpdateService):

    def __init__(self, identity_validation_provider: IIdentityValidationProvider | None = None):
        self._identity_validation_provider = (
            identity_validation_provider or ManualIdentityValidationProvider()
        )

    # ────────────────────────────────────────────────────────────────────────
    # Helpers internos
    # ────────────────────────────────────────────────────────────────────────

    def _to_schema(self, sol: SolicitudActualizacionIdentidad) -> SolicitudActualizacionSchema:
        return SolicitudActualizacionSchema(
            id=sol.id,
            cliente_id=sol.cliente_id,
            proveedor_id=sol.proveedor_id,
            pre_tipo_identificacion=sol.pre_tipo_identificacion,
            pre_numero_identificacion=sol.pre_numero_identificacion,
            pre_ruc=sol.pre_ruc,
            pre_razon_social=sol.pre_razon_social,
            pre_fecha_nacimiento=sol.pre_fecha_nacimiento,
            pre_tipo_persona=sol.pre_tipo_persona.value if sol.pre_tipo_persona else None,
            pre_es_extranjero=sol.pre_es_extranjero,
            pre_tipo_identificacion_representante=sol.pre_tipo_identificacion_representante,
            pre_numero_identificacion_representante=sol.pre_numero_identificacion_representante,
            pre_primer_nombre_representante=sol.pre_primer_nombre_representante,
            pre_segundo_nombre_representante=sol.pre_segundo_nombre_representante,
            pre_apellido_paterno_representante=sol.pre_apellido_paterno_representante,
            pre_apellido_materno_representante=sol.pre_apellido_materno_representante,
            pre_fecha_nacimiento_representante=sol.pre_fecha_nacimiento_representante,
            pre_sexo_representante=sol.pre_sexo_representante,
            estado=sol.estado,
            auto_aprobado=sol.auto_aprobado,
            es_registro_inicial=sol.es_registro_inicial,
            motivo_rechazo=sol.motivo_rechazo,
            revisado_por=sol.revisado_por,
            fecha_revision=sol.fecha_revision,
            created_at=sol.created_at,
            updated_at=sol.updated_at,
        )

    def _to_detail_schema(self, sol: SolicitudActualizacionIdentidad) -> SolicitudActualizacionDetailSchema:
        docs = [
            DocumentoStagingSchema(
                id=d.id,
                tipo_documento=d.tipo_documento,
                nombre_archivo=d.nombre_archivo,
                mime_type=d.mime_type,
                orden=d.orden,
                estado=d.estado,
                created_at=d.created_at,
            )
            for d in sol.documentos
        ]
        base = self._to_schema(sol)
        return SolicitudActualizacionDetailSchema(**base.model_dump(), documentos=docs)

    def _assert_no_pending(self, db: Session, cliente_id: int | None, proveedor_id: int | None) -> None:
        q = db.query(SolicitudActualizacionIdentidad).filter(
            SolicitudActualizacionIdentidad.estado == EstadoSolicitudActualizacionEnum.PENDIENTE
        )
        if cliente_id:
            q = q.filter(SolicitudActualizacionIdentidad.cliente_id == cliente_id)
        else:
            q = q.filter(SolicitudActualizacionIdentidad.proveedor_id == proveedor_id)
        if q.first():
            raise PendingIdentityUpdateError(
                "Ya existe una solicitud de actualización PENDIENTE. "
                "Espera a que el administrador la resuelva antes de enviar una nueva."
            )

    def _validate_cedula_unique_in_clientes(
        self,
        db: Session, numero: str, exclude_cliente_id: int | None = None
    ) -> None:
        q = db.query(Cliente).filter(Cliente.numero_identificacion == numero)
        if exclude_cliente_id:
            q = q.filter(Cliente.id != exclude_cliente_id)
        if q.first():
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"El número de identificación '{numero}' ya está en uso por otro cliente.",
            )

    def _validate_cedula_variant_unique_in_clientes(
        self,
        db: Session, numero: str, exclude_cliente_id: int | None = None
    ) -> None:
        """Verifica que no exista la variante cédula↔RUC del mismo titular en clientes."""
        variant = get_natural_person_ruc_variant(numero)
        if not variant:
            return
        q = db.query(Cliente).filter(Cliente.numero_identificacion == variant)
        if exclude_cliente_id:
            q = q.filter(Cliente.id != exclude_cliente_id)
        if q.first():
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=(
                    f"Ya existe un cliente con '{variant}', que corresponde al mismo titular "
                    f"que '{numero}'. La cédula y el RUC de persona natural del mismo titular "
                    "no pueden coexistir en clientes."
                ),
            )

    def _validate_ruc_unique_in_proveedores(
        self,
        db: Session, ruc: str, exclude_proveedor_id: int | None = None
    ) -> None:
        q = db.query(Proveedor).filter(Proveedor.ruc == ruc)
        if exclude_proveedor_id:
            q = q.filter(Proveedor.id != exclude_proveedor_id)
        if q.first():
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"El RUC '{ruc}' ya está en uso por otro proveedor.",
            )

    def _validate_cedula_unique_in_proveedores(
        self,
        db: Session, cedula: str, exclude_proveedor_id: int | None = None
    ) -> None:
        q = db.query(Proveedor).filter(Proveedor.cedula == cedula)
        if exclude_proveedor_id:
            q = q.filter(Proveedor.id != exclude_proveedor_id)
        if q.first():
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"La cédula '{cedula}' ya está en uso por otro proveedor.",
            )

    # ────────────────────────────────────────────────────────────────────────
    # Creación de solicitudes
    # ────────────────────────────────────────────────────────────────────────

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
    ) -> SolicitudActualizacionDetailSchema:
        """
        Crea y auto-aprueba una solicitud de actualización de identidad para
        un Cliente: en cuanto pasan los gates automáticos ya existentes
        (checksum de cédula/RUC, unicidad, edad, documentos requeridos,
        magic-bytes de archivo), la solicitud queda APROBADO en el mismo
        request -- no hay cola de revisión humana para cliente (sí la sigue
        habiendo para proveedor, sin cambios). Es el punto de entrada de
        Nivel 1 del registro por niveles (cliente en N0 que sube cédula +
        documento + fecha de nacimiento por primera vez).

        tipo_persona_identidad es la elección de 4 vías (Natural/Jurídica/
        Extranjero no nacionalizado/Extranjero nacionalizado) -- el servicio,
        no el cliente, deriva de ahí la tripleta real (tipo_persona,
        es_extranjero, tipo_identificacion) vía DERIVE_TIPO_PERSONA.
        """
        # FOR UPDATE: serializa envíos concurrentes de actualización de
        # identidad para el mismo cliente (doble-tap, dos dispositivos). Sin
        # el lock, dos transacciones podían pasar _assert_no_pending antes de
        # que cualquiera hiciera commit de su INSERT, y ambas terminaban
        # auto-aprobándose para el mismo cliente.
        cliente = (
            db.query(Cliente)
            .filter(Cliente.id == cliente_id)
            .with_for_update()
            .first()
        )
        if not cliente:
            raise HTTPException(status_code=404, detail="Cliente no encontrado")

        self._assert_no_pending(db, cliente_id=cliente_id, proveedor_id=None)

        tipo_persona, es_extranjero, tipo_identificacion = DERIVE_TIPO_PERSONA[tipo_persona_identidad]

        _validate_fecha_nacimiento(fecha_nacimiento)

        if tipo_identificacion in (
            TiposIdentificacionEnum.CEDULA, TiposIdentificacionEnum.RUC,
        ) and not validate(numero_identificacion):
            raise InvalidIdentificationNumberError(
                f"El número de identificación '{numero_identificacion}' no es válido "
                f"según el algoritmo del SRI/Registro Civil."
            )

        # Unicidad: no puede existir en otro cliente (sí puede existir en proveedor)
        self._validate_cedula_unique_in_clientes(
            db, numero_identificacion, exclude_cliente_id=cliente_id
        )

        # Unicidad de variante cédula↔RUC: misma persona no puede tener ambas formas en clientes
        self._validate_cedula_variant_unique_in_clientes(
            db, numero_identificacion, exclude_cliente_id=cliente_id
        )

        if tipo_persona != TipoPersonaEnum.J:
            # Natural / Extranjero (nacionalizado y no nacionalizado): el
            # nombre a mostrar es el del propio cliente, ya no se pide en el
            # registro Nivel 0 -- se exige acá junto con la identificación.
            faltantes_nombre = [
                nombre for nombre, val in {
                    "primer_nombre": primer_nombre,
                    "apellido_paterno": apellido_paterno,
                    "sexo": sexo,
                }.items()
                if not val or (isinstance(val, str) and not val.strip())
            ]
            if faltantes_nombre:
                raise HTTPException(
                    status_code=400,
                    detail=(
                        "Se requieren nombre, apellido y género: "
                        f"{', '.join(faltantes_nombre)}."
                    ),
                )

        if tipo_persona == TipoPersonaEnum.J:
            faltantes = [
                nombre for nombre, val in {
                    "tipo_identificacion_representante": tipo_identificacion_representante,
                    "numero_identificacion_representante": numero_identificacion_representante,
                    "primer_nombre_representante": primer_nombre_representante,
                    "apellido_paterno_representante": apellido_paterno_representante,
                    "fecha_nacimiento_representante": fecha_nacimiento_representante,
                    "sexo_representante": sexo_representante,
                    "fecha_constitucion": fecha_constitucion,
                }.items()
                if not val or (isinstance(val, str) and not val.strip())
            ]
            if faltantes:
                raise HTTPException(
                    status_code=400,
                    detail=(
                        "Para persona Jurídica se requieren los datos del representante "
                        f"legal: {', '.join(faltantes)}."
                    ),
                )
            _validate_fecha_nacimiento_representante(fecha_nacimiento_representante)
            _validate_fecha_constitucion(fecha_constitucion)
            if tipo_identificacion_representante in (
                TiposIdentificacionEnum.CEDULA, TiposIdentificacionEnum.RUC,
            ) and not validate(numero_identificacion_representante or ""):
                raise InvalidIdentificationNumberError(
                    f"El número de identificación del representante "
                    f"'{numero_identificacion_representante}' no es válido según el "
                    f"algoritmo del SRI/Registro Civil."
                )

        required_docs = _required_documents_for_cliente(tipo_persona)
        faltan_docs = [t for t in required_docs if not documentos.get(t)]
        if faltan_docs:
            raise MissingRequiredDocumentsError(
                f"Faltan los siguientes documentos requeridos: {', '.join(t.value for t in faltan_docs)}."
            )

        for tipo_doc, archivos in documentos.items():
            for archivo in (archivos or []):
                validate_document_file(archivo)

        es_juridica = tipo_persona == TipoPersonaEnum.J

        # Seam DIP: hoy solo se loguea (revisión sigue siendo manual). El día
        # que exista un proveedor externo, esto puede usarse para prellenar
        # un badge "verificado automáticamente" en la pantalla admin. Se le
        # pasa el nombre recién enviado en este mismo request -- no el
        # oficial de `cliente`, que en un alta inicial todavía está vacío y
        # en una corrección posterior está desactualizado -- y, si es
        # Jurídica, el del representante, que es la identidad que el
        # documento adjunto respalda.
        validation_result = self._identity_validation_provider.validate(
            db, tipo_identificacion, numero_identificacion,
            primer_nombre=primer_nombre_representante if es_juridica else primer_nombre,
            apellido_paterno=apellido_paterno_representante if es_juridica else apellido_paterno,
        )
        logger.info(
            "Validación de identidad para cliente %s: source=%s requires_manual_review=%s",
            cliente_id, validation_result.source, validation_result.requires_manual_review,
        )

        try:
            solicitud = SolicitudActualizacionIdentidad(
                cliente_id=cliente_id,
                pre_tipo_identificacion=tipo_identificacion.value,
                pre_numero_identificacion=numero_identificacion,
                pre_fecha_nacimiento=fecha_nacimiento,
                pre_primer_nombre=primer_nombre if not es_juridica else None,
                pre_segundo_nombre=segundo_nombre if not es_juridica else None,
                pre_apellido_paterno=apellido_paterno if not es_juridica else None,
                pre_apellido_materno=apellido_materno if not es_juridica else None,
                pre_sexo=sexo if not es_juridica else None,
                pre_fecha_constitucion=fecha_constitucion if es_juridica else None,
                pre_tipo_persona=tipo_persona,
                pre_es_extranjero=es_extranjero,
                pre_tipo_identificacion_representante=(
                    tipo_identificacion_representante.value
                    if es_juridica and tipo_identificacion_representante else None
                ),
                pre_numero_identificacion_representante=(
                    numero_identificacion_representante if es_juridica else None
                ),
                pre_primer_nombre_representante=(
                    primer_nombre_representante if es_juridica else None
                ),
                pre_segundo_nombre_representante=(
                    segundo_nombre_representante if es_juridica else None
                ),
                pre_apellido_paterno_representante=(
                    apellido_paterno_representante if es_juridica else None
                ),
                pre_apellido_materno_representante=(
                    apellido_materno_representante if es_juridica else None
                ),
                pre_fecha_nacimiento_representante=(
                    fecha_nacimiento_representante if es_juridica else None
                ),
                pre_sexo_representante=(
                    sexo_representante.value if es_juridica and sexo_representante else None
                ),
                estado=EstadoSolicitudActualizacionEnum.PENDIENTE,
                es_registro_inicial=cliente.nivel_registro != NivelRegistroClienteEnum.N1_APROBADO,
            )
            db.add(solicitud)
            db.flush()

            for tipo_doc, archivos in documentos.items():
                for orden, archivo in enumerate(archivos or [], start=1):
                    file_content, mime_type = read_document_file_bytes(archivo)
                    filename = archivo.filename or f"{tipo_doc.value}_{orden}"
                    doc = Documento(
                        cliente_id=cliente_id,
                        solicitud_actualizacion_id=solicitud.id,
                        tipo_documento=tipo_doc,
                        nombre_archivo=filename,
                        contenido_pdf=file_content,
                        mime_type=mime_type,
                        orden=orden,
                        estado=EstadoDocumentoEnum.PENDIENTE,
                    )
                    db.add(doc)

            # Auto-aprobación: los gates de arriba ya son la única condición
            # -- no queda revisión humana pendiente, así que la solicitud se
            # resuelve en el mismo request en vez de quedar PENDIENTE.
            # db.flush() antes de _apply_approval para que
            # solicitud.documentos vea los Documento recién agregados dentro
            # de esta misma transacción.
            db.flush()
            self._apply_approval(db, solicitud, revisor_usuario_id=None, now=datetime.now())
            solicitud.auto_aprobado = True

            db.commit()
            db.refresh(solicitud)
            solicitud.documentos  # eager load

            if background_tasks is not None:
                event_bus.publish(NotificationDispatchEvent(
                    method="identity_solicitud_approved_to_client_notify",
                    args=(cliente_id, solicitud.id),
                    background_tasks=background_tasks,
                ))

            return self._to_detail_schema(solicitud)

        except (InvalidIdentificationNumberError, MissingRequiredDocumentsError,
                InvalidFileTypeError, FileTooLargeError, PendingIdentityUpdateError):
            db.rollback()
            raise
        except IntegrityError as e:
            db.rollback()
            raise DatabaseError(f"Error de integridad al crear solicitud: {e!s}")
        except HTTPException:
            db.rollback()
            raise
        except Exception as e:
            db.rollback()
            raise DatabaseError(f"Error inesperado al crear solicitud: {e!s}")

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
    ) -> SolicitudActualizacionDetailSchema:
        """
        Crea una solicitud de actualización de identidad para un Proveedor.
        Nivel 1 del registro por niveles: RUC, cédula y razón social son
        obligatorios siempre, junto con los documentos requeridos (RUC,
        cédula y 4 fotos del local físico del negocio; el nombramiento del
        representante legal es opcional) -- ver
        utils/proveedor_documents.py::required_documents_for_provider.
        tipo_persona se movió a Nivel 1 (migración 097): si el proveedor
        todavía no lo tiene (alta por niveles real, no legado), es
        obligatorio declararlo acá.

        Cuando el tipo de persona (el que llega en este request o, si no
        llega, el que ya tiene el proveedor) es Jurídica, además son
        obligatorios los datos completos del representante legal (nombre,
        apellido, fecha de nacimiento 18-80 años y género) -- igual que ya
        exige submit_actualizacion_cliente para su propio representante.
        pre_cedula pasa a representar la cédula del
        representante legal en ese caso (Proveedor no tiene una columna de
        identificación de representante separada: a diferencia de Cliente,
        acá "cedula" siempre identifica a la persona física asociada al
        negocio, sea el proveedor mismo o su representante).

        Persona Natural sin cuenta aún: no se pide la cédula por separado --
        el titular de la cuenta bancaria del negocio es el proveedor mismo,
        así que si no llega pre_cedula se deriva de cuenta_ci_ruc (acepta
        cédula de 10 dígitos o el RUC natural equivalente de 13). Evita
        pedir el mismo número dos veces en el mismo formulario.

        Cuenta bancaria: si el proveedor todavía no tiene ninguna cuenta
        registrada (primer envío de Nivel 1), los datos de cuenta
        (cuenta_banco_id/numero_cuenta/tipo_cuenta/nombre_titular/ci_ruc) y
        el documento CERT_BANCARIO son obligatorios -- se crean juntos, en
        estado PENDIENTE_VERIFICACION, para que el certificado nunca quede
        desconectado de una cuenta real (ver migración 099). Si ya tiene
        una cuenta (esta es una corrección posterior de identidad), no se
        vuelve a pedir: agregar/corregir cuentas después de Nivel 1 es
        responsabilidad de submit_verificacion_cuenta.
        """
        # FOR UPDATE: mismo motivo que en submit_actualizacion_cliente -- sin
        # el lock, dos envíos concurrentes de actualización de identidad para
        # el mismo proveedor podían pasar _assert_no_pending y auto-aprobarse
        # ambos.
        proveedor = (
            db.query(Proveedor)
            .filter(Proveedor.id == proveedor_id)
            .with_for_update()
            .first()
        )
        if not proveedor:
            raise HTTPException(status_code=404, detail="Proveedor no encontrado")

        # RUC y razón social son obligatorios siempre, sin importar el tipo
        # de persona. No hay envío parcial de Nivel 1 -- a diferencia de una
        # corrección posterior de un solo campo, este endpoint siempre
        # exige el cuadro completo de identidad.
        if not pre_ruc:
            raise HTTPException(status_code=400, detail="El RUC es obligatorio.")
        if not pre_razon_social or not pre_razon_social.strip():
            raise HTTPException(
                status_code=400, detail="La razón social es obligatoria."
            )

        if proveedor.tipo_persona is None and pre_tipo_persona is None:
            raise HTTPException(
                status_code=400,
                detail="Debe indicar el tipo de persona (Natural o Jurídica).",
            )

        tipo_persona_efectivo = pre_tipo_persona or proveedor.tipo_persona
        # Ya se validó arriba que al menos uno de los dos no es None.
        assert tipo_persona_efectivo is not None
        es_juridica = tipo_persona_efectivo == TipoPersonaEnum.J
        try:
            validate_activity_date(pre_fecha_inicio_actividad_comercial,
                                   fecha_nacimiento_representante or proveedor.fecha_nacimiento_representante,
                                   not es_juridica)
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc

        # RECHAZADA no cuenta como "ya tiene cuenta": esa cuenta nunca podrá
        # usarse, así que una nueva solicitud de identidad debe poder traer
        # una cuenta de reemplazo (mismo criterio que el frontend, que solo
        # lista cuentas ACTIVO/PENDIENTE_VERIFICACION para decidir si mostrar
        # los campos de cuenta).
        tiene_cuenta = (
            db.query(Cuenta.id)
            .filter(
                Cuenta.usuario_id == proveedor.usuario_id,
                Cuenta.estado != EstadoCuentaEnum.RECHAZADA,
            )
            .first()
            is not None
        )

        if not es_juridica and not tiene_cuenta and not pre_cedula and cuenta_ci_ruc:
            # Persona Natural sin cuenta aún: no se pide la cédula dos
            # veces -- el titular de la cuenta bancaria del negocio ES el
            # proveedor, así que se reutiliza ese número como identidad.
            # cuenta_ci_ruc puede venir como cédula (10 dígitos) o como el
            # RUC natural equivalente (13, cédula + "001").
            if len(cuenta_ci_ruc) == 10:
                pre_cedula = cuenta_ci_ruc
            elif len(cuenta_ci_ruc) == 13:
                pre_cedula = get_natural_person_ruc_variant(cuenta_ci_ruc) or cuenta_ci_ruc

        if not pre_cedula:
            raise HTTPException(status_code=400, detail="La cédula es obligatoria.")

        if es_juridica:
            faltantes = [
                nombre for nombre, val in {
                    "primer_nombre_representante": primer_nombre_representante,
                    "apellido_paterno_representante": apellido_paterno_representante,
                    "fecha_nacimiento_representante": fecha_nacimiento_representante,
                    "sexo_representante": sexo_representante,
                }.items()
                if not val or (isinstance(val, str) and not val.strip())
            ]
            if faltantes:
                raise HTTPException(
                    status_code=400,
                    detail=(
                        "Para persona Jurídica se requieren los datos del "
                        f"representante legal: {', '.join(faltantes)}."
                    ),
                )
            _validate_fecha_nacimiento_representante(fecha_nacimiento_representante)

        self._assert_no_pending(db, cliente_id=None, proveedor_id=proveedor_id)

        cuenta_reutilizable = None
        certificado_anterior = None
        if not tiene_cuenta:
            cuenta_faltantes = [
                nombre for nombre, val in {
                    "cuenta_banco_id": cuenta_banco_id,
                    "cuenta_numero_cuenta": cuenta_numero_cuenta,
                    "cuenta_tipo_cuenta": cuenta_tipo_cuenta,
                    "cuenta_nombre_titular": cuenta_nombre_titular,
                    "cuenta_ci_ruc": cuenta_ci_ruc,
                }.items()
                if not val or (isinstance(val, str) and not val.strip())
            ]
            if cuenta_faltantes:
                raise HTTPException(
                    status_code=400,
                    detail=(
                        "Debe registrar la cuenta bancaria del negocio junto con su "
                        f"certificado: faltan {', '.join(cuenta_faltantes)}."
                    ),
                )
            # cuenta_faltantes vacío ya garantiza que estos no son None --
            # se lo hace explícito para el chequeo de tipos estático.
            assert cuenta_banco_id is not None
            assert cuenta_numero_cuenta is not None
            if not banco_repository.get_by_id(db, cuenta_banco_id):
                raise HTTPException(
                    status_code=404, detail="Banco no encontrado"
                )
            existente = cuenta_repository.get_by_numero_cuenta(db, cuenta_numero_cuenta)
            if existente:
                solicitud_anterior = (
                    db.query(SolicitudActualizacionIdentidad.id)
                    .filter_by(
                        proveedor_id=proveedor_id,
                        cuenta_id=existente.id,
                        estado=EstadoSolicitudActualizacionEnum.RECHAZADO,
                    )
                    .first()
                )
                if (
                    existente.usuario_id != proveedor.usuario_id
                    or existente.estado != EstadoCuentaEnum.RECHAZADA
                    or not solicitud_anterior
                ):
                    raise HTTPException(status_code=409, detail="El número de cuenta ya está registrado")
                cuenta_reutilizable = existente
                # El certificado anterior sirve si los datos que acredita siguen siendo los mismos.
                if (
                    existente.banco_id == cuenta_banco_id
                    and existente.tipo_cuenta == cuenta_tipo_cuenta
                    and existente.ci_ruc == cuenta_ci_ruc
                    and existente.nombre_titular == cuenta_nombre_titular
                    and not documentos.get(TipoDocumentoEnum.CERT_BANCARIO)
                ):
                    certificado_anterior = (
                        db.query(Documento)
                        .filter_by(
                            proveedor_id=proveedor_id,
                            cuenta_id=existente.id,
                            tipo_documento=TipoDocumentoEnum.CERT_BANCARIO,
                            solicitud_actualizacion_id=None,
                            estado=EstadoDocumentoEnum.PENDIENTE,
                        )
                        .order_by(Documento.id.desc())
                        .first()
                    )

        if pre_ruc:
            if not validate(pre_ruc):
                raise InvalidIdentificationNumberError(
                    f"El RUC '{pre_ruc}' no es válido según el algoritmo del SRI."
                )
            self._validate_ruc_unique_in_proveedores(
                db, pre_ruc, exclude_proveedor_id=proveedor_id
            )

        if pre_cedula:
            if not validate(pre_cedula):
                raise InvalidIdentificationNumberError(
                    f"La cédula '{pre_cedula}' no es válida según el algoritmo del Registro Civil."
                )
            self._validate_cedula_unique_in_proveedores(
                db, pre_cedula, exclude_proveedor_id=proveedor_id
            )

        required_document_types = required_documents_for_provider(tipo_persona_efectivo)
        if tiene_cuenta or certificado_anterior:
            required_document_types -= {TipoDocumentoEnum.CERT_BANCARIO}
        missing = required_document_types - set(documentos.keys())
        if missing:
            raise MissingRequiredDocumentsError(
                f"Faltan los siguientes documentos requeridos: {', '.join(t.value for t in missing)}"
            )

        for tipo_doc, archivos in documentos.items():
            max_permitido = _MAX_DOCUMENTOS_POR_TIPO_PROVEEDOR.get(tipo_doc)
            if max_permitido is not None and len(archivos or []) > max_permitido:
                raise HTTPException(
                    status_code=400,
                    detail=(
                        f"Se permiten máximo {max_permitido} archivo(s) para "
                        f"{tipo_doc.value}. Recibido: {len(archivos)}."
                    ),
                )
            for archivo in (archivos or []):
                validate_document_file(archivo)

        try:
            solicitud = SolicitudActualizacionIdentidad(
                proveedor_id=proveedor_id,
                pre_numero_identificacion=pre_cedula,
                pre_ruc=pre_ruc,
                pre_razon_social=pre_razon_social.strip(),
                pre_fecha_constitucion=pre_fecha_inicio_actividad_comercial,
                pre_tipo_persona=pre_tipo_persona,
                pre_primer_nombre_representante=(
                    primer_nombre_representante if es_juridica else None
                ),
                pre_segundo_nombre_representante=(
                    segundo_nombre_representante if es_juridica else None
                ),
                pre_apellido_paterno_representante=(
                    apellido_paterno_representante if es_juridica else None
                ),
                pre_apellido_materno_representante=(
                    apellido_materno_representante if es_juridica else None
                ),
                pre_fecha_nacimiento_representante=(
                    fecha_nacimiento_representante if es_juridica else None
                ),
                pre_sexo_representante=(
                    sexo_representante.value if es_juridica and sexo_representante else None
                ),
                estado=EstadoSolicitudActualizacionEnum.PENDIENTE,
                es_registro_inicial=proveedor.estado in (
                    EstadoProveedorEnum.PERFIL_INCOMPLETO,
                    EstadoProveedorEnum.PENDIENTE,
                ),
            )
            db.add(solicitud)
            db.flush()

            cuenta = None
            if not tiene_cuenta:
                cuenta = cuenta_reutilizable or Cuenta(
                    usuario_id=proveedor.usuario_id,
                    numero_cuenta=cuenta_numero_cuenta,
                )
                cuenta.banco_id = cuenta_banco_id
                cuenta.tipo_cuenta = TipoCuentaEnum(cuenta_tipo_cuenta)
                cuenta.nombre_titular = cuenta_nombre_titular
                cuenta.ci_ruc = cuenta_ci_ruc
                cuenta.email = cuenta_email or (cuenta_reutilizable.email if cuenta_reutilizable else None)
                cuenta.estado = EstadoCuentaEnum.PENDIENTE_VERIFICACION
                db.add(cuenta)
                db.flush()
                solicitud.cuenta_id = cuenta.id
                if certificado_anterior:
                    certificado_anterior.solicitud_actualizacion_id = solicitud.id

            for tipo_doc, archivos in documentos.items():
                for orden, archivo in enumerate(archivos or [], start=1):
                    file_content, mime_type = read_document_file_bytes(archivo)
                    filename = archivo.filename or f"{tipo_doc.value}_{orden}"
                    doc = Documento(
                        proveedor_id=proveedor_id,
                        solicitud_actualizacion_id=solicitud.id,
                        cuenta_id=(cuenta.id if cuenta and tipo_doc == TipoDocumentoEnum.CERT_BANCARIO else None),
                        tipo_documento=tipo_doc,
                        nombre_archivo=filename,
                        contenido_pdf=file_content,
                        mime_type=mime_type,
                        orden=orden,
                        estado=EstadoDocumentoEnum.PENDIENTE,
                    )
                    db.add(doc)

            enqueue_business_email(db, proveedor.usuario_id, proveedor.usuario.email, 'request_received', solicitud.id)
            db.commit()
            db.refresh(solicitud)
            solicitud.documentos
            return self._to_detail_schema(solicitud)

        except (InvalidIdentificationNumberError, MissingRequiredDocumentsError,
                InvalidFileTypeError, FileTooLargeError, PendingIdentityUpdateError):
            db.rollback()
            raise
        except IntegrityError as e:
            db.rollback()
            raise DatabaseError(f"Error de integridad al crear solicitud: {e!s}")
        except HTTPException:
            db.rollback()
            raise
        except Exception as e:
            db.rollback()
            raise DatabaseError(f"Error inesperado al crear solicitud: {e!s}")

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
    ) -> SolicitudActualizacionDetailSchema:
        """
        Agrega una cuenta bancaria adicional a un proveedor que ya pasó
        Nivel 1 (POST /cuentas/ delega acá cuando quien la agrega es un
        proveedor). Exige el mismo respaldo documental y la misma revisión
        de admin que la cuenta inicial de submit_actualizacion_proveedor --
        reutiliza el mismo inbox y los mismos endpoints de aprobar/rechazar,
        con una solicitud que trae solo cuenta_id (sin pre_* de identidad).
        La cuenta nace PENDIENTE_VERIFICACION y no puede usarse para
        cobrar/retirar hasta que un admin la apruebe (ver migración 099).
        """
        proveedor = db.query(Proveedor).filter(Proveedor.id == proveedor_id).first()
        if not proveedor:
            raise HTTPException(status_code=404, detail="Proveedor no encontrado")
        if proveedor.estado != EstadoProveedorEnum.ACTIVO:
            raise HTTPException(
                status_code=400,
                detail="Debes completar la verificación de tu negocio (Nivel 1) antes de agregar otra cuenta bancaria.",
            )

        self._assert_no_pending(db, cliente_id=None, proveedor_id=proveedor_id)

        if not banco_repository.get_by_id(db, banco_id):
            raise HTTPException(status_code=404, detail="Banco no encontrado")
        if cuenta_repository.get_by_numero_cuenta(db, numero_cuenta):
            raise HTTPException(
                status_code=409, detail="El número de cuenta ya está registrado"
            )
        if not documento_cert_bancario:
            raise MissingRequiredDocumentsError(
                "Debes adjuntar el certificado bancario que respalde la nueva cuenta."
            )
        for archivo in documento_cert_bancario:
            validate_document_file(archivo)

        try:
            cuenta = Cuenta(
                banco_id=banco_id,
                usuario_id=proveedor.usuario_id,
                numero_cuenta=numero_cuenta,
                tipo_cuenta=TipoCuentaEnum(tipo_cuenta),
                nombre_titular=nombre_titular,
                ci_ruc=ci_ruc,
                email=email,
                estado=EstadoCuentaEnum.PENDIENTE_VERIFICACION,
            )
            db.add(cuenta)
            db.flush()

            solicitud = SolicitudActualizacionIdentidad(
                proveedor_id=proveedor_id,
                cuenta_id=cuenta.id,
                estado=EstadoSolicitudActualizacionEnum.PENDIENTE,
                es_registro_inicial=False,
            )
            db.add(solicitud)
            db.flush()

            for orden, archivo in enumerate(documento_cert_bancario, start=1):
                file_content, mime_type = read_document_file_bytes(archivo)
                filename = archivo.filename or f"CERT_BANCARIO_{orden}"
                doc = Documento(
                    proveedor_id=proveedor_id,
                    solicitud_actualizacion_id=solicitud.id,
                    cuenta_id=cuenta.id,
                    tipo_documento=TipoDocumentoEnum.CERT_BANCARIO,
                    nombre_archivo=filename,
                    contenido_pdf=file_content,
                    mime_type=mime_type,
                    orden=orden,
                    estado=EstadoDocumentoEnum.PENDIENTE,
                )
                db.add(doc)

            db.commit()
            db.refresh(solicitud)
            solicitud.documentos
            return self._to_detail_schema(solicitud)

        except (MissingRequiredDocumentsError, InvalidFileTypeError,
                FileTooLargeError, PendingIdentityUpdateError):
            db.rollback()
            raise
        except IntegrityError as e:
            db.rollback()
            raise DatabaseError(f"Error de integridad al registrar la cuenta: {e!s}")
        except HTTPException:
            db.rollback()
            raise
        except Exception as e:
            db.rollback()
            raise DatabaseError(f"Error inesperado al registrar la cuenta: {e!s}")

    # ────────────────────────────────────────────────────────────────────────
    # Aprobación / Rechazo (administrador)
    # ────────────────────────────────────────────────────────────────────────

    def _sync_proveedor_representante(
        self,
        proveedor: Proveedor,
        solicitud: SolicitudActualizacionIdentidad,
    ) -> None:
        """Copia (o limpia) los datos del representante legal del proveedor al
        aprobar una solicitud. Se basa en proveedor.tipo_persona, no en
        solicitud.pre_tipo_persona: el caller ya copió pre_tipo_persona ->
        proveedor.tipo_persona antes de llamar acá, así que este campo
        también refleja el tipo vigente cuando la solicitud no lo reenvió
        (ej. una corrección posterior de un proveedor que ya era Jurídica) --
        en ese caso solicitud.pre_tipo_persona queda None pero los campos
        pre_*_representante sí vienen poblados (submit_actualizacion_proveedor
        los exige con el tipo_persona ya vigente del proveedor)."""
        if proveedor.tipo_persona == TipoPersonaEnum.J:
            proveedor.primer_nombre_representante = solicitud.pre_primer_nombre_representante
            proveedor.segundo_nombre_representante = solicitud.pre_segundo_nombre_representante
            proveedor.apellido_paterno_representante = solicitud.pre_apellido_paterno_representante
            proveedor.apellido_materno_representante = solicitud.pre_apellido_materno_representante
            proveedor.fecha_nacimiento_representante = solicitud.pre_fecha_nacimiento_representante
            proveedor.sexo_representante = (
                SexoEnum(solicitud.pre_sexo_representante)
                if solicitud.pre_sexo_representante else None
            )
        else:
            # Ya no es (o nunca fue) Jurídica: limpiar representante obsoleto.
            proveedor.primer_nombre_representante = None
            proveedor.segundo_nombre_representante = None
            proveedor.apellido_paterno_representante = None
            proveedor.apellido_materno_representante = None
            proveedor.fecha_nacimiento_representante = None
            proveedor.sexo_representante = None

    def _apply_approval(
        self,
        db: Session,
        solicitud: SolicitudActualizacionIdentidad,
        revisor_usuario_id: int | None,
        now: datetime,
    ) -> None:
        """
        Mutación compartida de una aprobación, manual o automática: mueve los
        campos PRE_ a los oficiales, marca documentos VERIFICADO y cierra la
        solicitud como APROBADO. No comitea ni notifica -- lo hace cada
        caller (approve_solicitud para el camino manual/admin,
        submit_actualizacion_cliente para el auto-aprobado de cliente).
        revisor_usuario_id queda NULL cuando no hubo un admin humano
        (auto-aprobación) -- eso es lo que distingue el camino manual del
        automático, junto con el flag solicitud.auto_aprobado que pone el
        caller.
        """
        if solicitud.cliente_id:
            # Cliente: siempre mover PRE_ -> campos oficiales, sea alta
            # inicial (Nivel 1) o una corrección posterior de un cliente
            # ya aprobado -- a diferencia del registro atómico viejo, con
            # el registro por niveles los datos de identidad SIEMPRE
            # llegan en staging, nunca directo en campos oficiales.
            cliente = db.query(Cliente).filter(Cliente.id == solicitud.cliente_id).first()
            if cliente:
                if solicitud.pre_tipo_identificacion:
                    cliente.tipo_identificacion = TiposIdentificacionEnum(
                        solicitud.pre_tipo_identificacion
                    )
                if solicitud.pre_numero_identificacion:
                    cliente.numero_identificacion = solicitud.pre_numero_identificacion
                if solicitud.pre_fecha_nacimiento:
                    cliente.fecha_nacimiento = solicitud.pre_fecha_nacimiento

                if solicitud.pre_tipo_persona:
                    # None = solicitud enviada antes de esta migración; no
                    # tocar tipo_persona/es_extranjero/representante en ese caso.
                    cliente.tipo_persona = solicitud.pre_tipo_persona
                    if solicitud.pre_es_extranjero is not None:
                        cliente.es_extranjero = solicitud.pre_es_extranjero

                    if solicitud.pre_tipo_persona == TipoPersonaEnum.J:
                        cliente.tipo_identificacion_representante = solicitud.pre_tipo_identificacion_representante
                        cliente.numero_identificacion_representante = solicitud.pre_numero_identificacion_representante
                        cliente.primer_nombre_representante = solicitud.pre_primer_nombre_representante
                        cliente.segundo_nombre_representante = solicitud.pre_segundo_nombre_representante
                        cliente.apellido_paterno_representante = solicitud.pre_apellido_paterno_representante
                        cliente.apellido_materno_representante = solicitud.pre_apellido_materno_representante
                        cliente.fecha_nacimiento_representante = solicitud.pre_fecha_nacimiento_representante
                        cliente.sexo_representante = solicitud.pre_sexo_representante
                        if solicitud.pre_fecha_constitucion:
                            cliente.fecha_constitucion = solicitud.pre_fecha_constitucion

                        # Jurídica no tiene nombre propio -- el nombre que
                        # se muestra del cliente en toda la app pasa a ser
                        # el del representante legal que se acaba de
                        # validar.
                        cliente.primer_nombre = solicitud.pre_primer_nombre_representante
                        cliente.segundo_nombre = solicitud.pre_segundo_nombre_representante
                        cliente.apellido_paterno = solicitud.pre_apellido_paterno_representante
                        cliente.apellido_materno = solicitud.pre_apellido_materno_representante
                    else:
                        # Cliente no es (o dejó de ser) Jurídica: limpiar
                        # datos de representante obsoletos del cliente.
                        cliente.tipo_identificacion_representante = None
                        cliente.numero_identificacion_representante = None
                        cliente.primer_nombre_representante = None
                        cliente.segundo_nombre_representante = None
                        cliente.apellido_paterno_representante = None
                        cliente.apellido_materno_representante = None
                        cliente.fecha_nacimiento_representante = None
                        cliente.sexo_representante = None

                        if solicitud.pre_primer_nombre:
                            cliente.primer_nombre = solicitud.pre_primer_nombre
                            cliente.segundo_nombre = solicitud.pre_segundo_nombre
                            cliente.apellido_paterno = solicitud.pre_apellido_paterno
                            cliente.apellido_materno = solicitud.pre_apellido_materno
                        if solicitud.pre_sexo:
                            cliente.sexo = solicitud.pre_sexo

                cliente.nivel_registro = NivelRegistroClienteEnum.N1_APROBADO
                cliente.updated_at = now

        elif solicitud.es_registro_inicial:
            # Registro inicial de proveedor (Nivel 0 -> Nivel 1): copiar
            # PRE_ -> campos oficiales igual que la rama de abajo. En el
            # registro atómico legado estos campos ya estaban seteados con
            # el mismo valor (register_provider los copia a pre_* al crear
            # la solicitud), así que la copia es idempotente ahí; en el
            # flujo real por niveles es la única vez que ruc/cedula/fecha
            # de creación de empresa se escriben en Proveedor.
            if solicitud.proveedor_id:
                proveedor = db.query(Proveedor).filter(
                    Proveedor.id == solicitud.proveedor_id
                ).first()
                if proveedor:
                    if solicitud.pre_ruc:
                        proveedor.ruc = solicitud.pre_ruc
                    if solicitud.pre_numero_identificacion:
                        proveedor.cedula = solicitud.pre_numero_identificacion
                    if solicitud.pre_razon_social:
                        proveedor.razon_social = solicitud.pre_razon_social
                    if solicitud.pre_fecha_constitucion:
                        proveedor.fecha_inicio_actividad_comercial = solicitud.pre_fecha_constitucion
                    if solicitud.pre_tipo_persona:
                        proveedor.tipo_persona = solicitud.pre_tipo_persona
                    self._sync_proveedor_representante(proveedor, solicitud)
                    if proveedor.estado in (
                        EstadoProveedorEnum.PENDIENTE,
                        EstadoProveedorEnum.PERFIL_INCOMPLETO,
                    ):
                        proveedor.estado = EstadoProveedorEnum.ACTIVO
                    if revisor_usuario_id is not None:
                        proveedor.verificado_por = revisor_usuario_id
                        proveedor.fecha_verificacion = now
                    proveedor.updated_at = now
        else:
            # Actualización posterior de proveedor: mover PRE_ → campos oficiales.
            if solicitud.proveedor_id:
                proveedor = db.query(Proveedor).filter(
                    Proveedor.id == solicitud.proveedor_id
                ).first()
                if proveedor:
                    if solicitud.pre_ruc:
                        proveedor.ruc = solicitud.pre_ruc
                    if solicitud.pre_numero_identificacion:
                        proveedor.cedula = solicitud.pre_numero_identificacion
                    if solicitud.pre_razon_social:
                        proveedor.razon_social = solicitud.pre_razon_social
                    if solicitud.pre_tipo_persona:
                        proveedor.tipo_persona = solicitud.pre_tipo_persona
                    self._sync_proveedor_representante(proveedor, solicitud)
                    # Cualquier aprobación de identidad debe dejar al
                    # proveedor operable, sin importar cómo se haya
                    # clasificado es_registro_inicial (ese flag se infiere
                    # en el momento del envío y puede desalinearse del
                    # estado real, p. ej. tras un rechazo previo).
                    if proveedor.estado in (
                        EstadoProveedorEnum.PENDIENTE,
                        EstadoProveedorEnum.PERFIL_INCOMPLETO,
                    ):
                        proveedor.estado = EstadoProveedorEnum.ACTIVO
                    if revisor_usuario_id is not None:
                        proveedor.verificado_por = revisor_usuario_id
                        proveedor.fecha_verificacion = now
                    proveedor.updated_at = now

        # No se desvincula el documento de la solicitud (ya no se hace
        # doc.solicitud_actualizacion_id = None acá): la auditoría asíncrona
        # de solicitudes auto-aprobadas necesita poder ver el documento real,
        # no solo los campos pre_* -- confirmado por grep que ningún otro
        # código depende de que ese FK quede en NULL tras aprobar.
        for doc in solicitud.documentos:
            doc.estado = EstadoDocumentoEnum.VERIFICADO
            doc.verificado = True
            doc.verificado_por = revisor_usuario_id
            doc.fecha_verificacion = now

        # Cuenta bancaria en verificación (ver migración 099) -- aplica
        # tanto al alta inicial de Nivel 1 (solicitud con identidad +
        # cuenta_id juntos) como a una solicitud de solo-cuenta posterior.
        cuenta_ids_to_activate = {
            cid for cid in [solicitud.cuenta_id, *[d.cuenta_id for d in solicitud.documentos]] if cid
        }
        for cid in cuenta_ids_to_activate:
            cuenta = db.query(Cuenta).filter(Cuenta.id == cid).first()
            if cuenta and cuenta.estado == EstadoCuentaEnum.PENDIENTE_VERIFICACION:
                cuenta.estado = EstadoCuentaEnum.ACTIVO
                cuenta.updated_at = now

        solicitud.estado = EstadoSolicitudActualizacionEnum.APROBADO
        solicitud.revisado_por = revisor_usuario_id
        solicitud.fecha_revision = now
        solicitud.updated_at = now

    def approve_solicitud(
        self,
        db: Session,
        solicitud_id: int,
        admin_usuario_id: int,
        background_tasks: BackgroundTasks | None = None,
    ) -> SolicitudActualizacionDetailSchema:
        """
        Aprueba la solicitud (camino manual/admin):
        - Mueve los datos de los campos PRE_ a los campos oficiales.
        - Marca los documentos staging como VERIFICADO.
        - Cierra la solicitud como APROBADO.
        """
        solicitud = db.query(SolicitudActualizacionIdentidad).filter(
            SolicitudActualizacionIdentidad.id == solicitud_id
        ).with_for_update().first()

        if not solicitud:
            raise SolicitudNotFoundError(f"Solicitud {solicitud_id} no encontrada.")

        if solicitud.estado != EstadoSolicitudActualizacionEnum.PENDIENTE:
            raise InvalidSolicitudStateError(
                f"La solicitud ya fue procesada con estado '{solicitud.estado.value}'. "
                "Solo se pueden aprobar solicitudes en estado PENDIENTE."
            )
        if solicitud.proveedor_id and self._get_observaciones(db, solicitud.id):
            raise InvalidSolicitudStateError(
                "Espera a que el negocio reenvíe las correcciones solicitadas."
            )


        now = datetime.now()

        try:
            self._apply_approval(db, solicitud, admin_usuario_id, now)

            if solicitud.proveedor_id and solicitud.pre_ruc is not None:
                enqueue_business_email(db, solicitud.proveedor.usuario_id, solicitud.proveedor.usuario.email,
                    'approved' if solicitud.es_registro_inicial else 'update_approved', solicitud.id)
            db.commit()
            db.refresh(solicitud)
            solicitud.documentos

            if background_tasks is not None and solicitud.cliente_id:
                event_bus.publish(NotificationDispatchEvent(
                    method="identity_solicitud_approved_to_client_notify",
                    args=(solicitud.cliente_id, solicitud.id),
                    background_tasks=background_tasks,
                ))
            elif background_tasks is not None and solicitud.proveedor_id:
                event_bus.publish(NotificationDispatchEvent(
                    method="identity_solicitud_approved_to_provider_notify",
                    args=(
                        solicitud.proveedor_id,
                        solicitud.id,
                        solicitud.pre_ruc is None,
                    ),
                    background_tasks=background_tasks,
                ))

            return self._to_detail_schema(solicitud)

        except (SolicitudNotFoundError, InvalidSolicitudStateError):
            db.rollback()
            raise
        except IntegrityError as e:
            db.rollback()
            raise DatabaseError(f"Error de integridad al aprobar solicitud: {e!s}")
        except Exception as e:
            db.rollback()
            raise DatabaseError(f"Error inesperado al aprobar solicitud: {e!s}")

    def reject_solicitud(
        self,
        db: Session,
        solicitud_id: int,
        admin_usuario_id: int,
        motivo_rechazo: str,
        background_tasks: BackgroundTasks | None = None,
    ) -> SolicitudActualizacionDetailSchema:
        """
        Rechaza la solicitud:
        - Elimina los documentos staging adjuntos.
        - Guarda el motivo de rechazo.
        - Cierra la solicitud como RECHAZADO.
        """
        solicitud = db.query(SolicitudActualizacionIdentidad).filter(
            SolicitudActualizacionIdentidad.id == solicitud_id
        ).with_for_update().first()

        if not solicitud:
            raise SolicitudNotFoundError(f"Solicitud {solicitud_id} no encontrada.")

        if solicitud.estado != EstadoSolicitudActualizacionEnum.PENDIENTE:
            raise InvalidSolicitudStateError(
                f"La solicitud ya fue procesada con estado '{solicitud.estado.value}'. "
                "Solo se pueden rechazar solicitudes en estado PENDIENTE."
            )

        now = datetime.now()

        try:
            if solicitud.es_registro_inicial:
                # Registro inicial: no borrar los documentos, solo desvincularlos del staging
                for doc in solicitud.documentos:
                    doc.solicitud_actualizacion_id = None
            else:
                # Actualización posterior: eliminar documentos staging
                for doc in list(solicitud.documentos):
                    db.delete(doc)

            if solicitud.cliente_id:
                cliente = db.query(Cliente).filter(Cliente.id == solicitud.cliente_id).first()
                # No degradar a un cliente que ya está aprobado (ej. rechazo
                # de una corrección de cédula posterior a su Nivel 1) -- solo
                # baja a RECHAZADO si todavía no había llegado a aprobarse.
                if cliente and cliente.nivel_registro != NivelRegistroClienteEnum.N1_APROBADO:
                    cliente.nivel_registro = NivelRegistroClienteEnum.N1_RECHAZADO

            if solicitud.cuenta_id:
                cuenta = db.query(Cuenta).filter(Cuenta.id == solicitud.cuenta_id).first()
                if cuenta and cuenta.estado == EstadoCuentaEnum.PENDIENTE_VERIFICACION:
                    cuenta.estado = EstadoCuentaEnum.RECHAZADA
                    cuenta.updated_at = now

            motivo_rechazo_limpio = motivo_rechazo.strip()
            solicitud.estado = EstadoSolicitudActualizacionEnum.RECHAZADO
            solicitud.motivo_rechazo = motivo_rechazo_limpio
            solicitud.revisado_por = admin_usuario_id
            solicitud.fecha_revision = now
            solicitud.updated_at = now

            if solicitud.proveedor_id and solicitud.pre_ruc is not None:
                enqueue_business_email(db, solicitud.proveedor.usuario_id, solicitud.proveedor.usuario.email,
                    'rejected', solicitud.id, details=(("Motivo del rechazo", motivo_rechazo_limpio),))
            db.commit()
            db.refresh(solicitud)

            if background_tasks is not None and solicitud.cliente_id:
                event_bus.publish(NotificationDispatchEvent(
                    method="identity_solicitud_rejected_to_client_notify",
                    args=(solicitud.cliente_id, solicitud.id, motivo_rechazo_limpio),
                    background_tasks=background_tasks,
                ))
            elif background_tasks is not None and solicitud.proveedor_id:
                event_bus.publish(NotificationDispatchEvent(
                    method="identity_solicitud_rejected_to_provider_notify",
                    args=(
                        solicitud.proveedor_id,
                        solicitud.id,
                        motivo_rechazo_limpio,
                        solicitud.pre_ruc is None,
                    ),
                    background_tasks=background_tasks,
                ))

            return self._to_detail_schema(solicitud)

        except (SolicitudNotFoundError, InvalidSolicitudStateError):
            db.rollback()
            raise
        except Exception as e:
            db.rollback()
            raise DatabaseError(f"Error inesperado al rechazar solicitud: {e!s}")

    # ────────────────────────────────────────────────────────────────────────
    # Consultas
    # ────────────────────────────────────────────────────────────────────────

    def get_pending_solicitudes(
        self,
        db: Session,
        skip: int = 0,
        limit: int = 50,
    ) -> list[SolicitudActualizacionDetailSchema]:
        solicitudes = (
            db.query(SolicitudActualizacionIdentidad)
            .filter(SolicitudActualizacionIdentidad.estado == EstadoSolicitudActualizacionEnum.PENDIENTE)
            .order_by(SolicitudActualizacionIdentidad.created_at.asc())
            .offset(skip)
            .limit(limit)
            .all()
        )
        result = []
        for sol in solicitudes:
            sol.documentos  # eager load
            result.append(self._to_detail_schema(sol))
        return result

    def get_all_solicitudes(
        self,
        db: Session,
        estado: EstadoSolicitudActualizacionEnum | None = None,
        auto_aprobado: bool | None = None,
        skip: int = 0,
        limit: int = 50,
    ) -> list[SolicitudActualizacionDetailSchema]:
        q = db.query(SolicitudActualizacionIdentidad)
        if estado:
            q = q.filter(SolicitudActualizacionIdentidad.estado == estado)
        if auto_aprobado is not None:
            q = q.filter(SolicitudActualizacionIdentidad.auto_aprobado == auto_aprobado)
        solicitudes = q.order_by(
            SolicitudActualizacionIdentidad.created_at.desc()
        ).offset(skip).limit(limit).all()
        result = []
        for sol in solicitudes:
            sol.documentos
            result.append(self._to_detail_schema(sol))
        return result

    def get_solicitud_by_id(
        self,
        db: Session, solicitud_id: int
    ) -> SolicitudActualizacionDetailSchema:
        sol = db.query(SolicitudActualizacionIdentidad).filter(
            SolicitudActualizacionIdentidad.id == solicitud_id
        ).first()
        if not sol:
            raise SolicitudNotFoundError(f"Solicitud {solicitud_id} no encontrada.")
        sol.documentos
        return self._to_detail_schema(sol)

    def get_solicitudes_by_cliente(
        self,
        db: Session, cliente_id: int
    ) -> list[SolicitudActualizacionDetailSchema]:
        solicitudes = (
            db.query(SolicitudActualizacionIdentidad)
            .filter(SolicitudActualizacionIdentidad.cliente_id == cliente_id)
            .order_by(SolicitudActualizacionIdentidad.created_at.desc())
            .all()
        )
        result = []
        for sol in solicitudes:
            sol.documentos
            result.append(self._to_detail_schema(sol))
        return result

    def get_solicitudes_by_proveedor(
        self,
        db: Session, proveedor_id: int
    ) -> list[SolicitudActualizacionDetailSchema]:
        solicitudes = (
            db.query(SolicitudActualizacionIdentidad)
            .filter(SolicitudActualizacionIdentidad.proveedor_id == proveedor_id)
            .order_by(SolicitudActualizacionIdentidad.created_at.desc())
            .all()
        )
        result = []
        for sol in solicitudes:
            detail = self._to_detail_schema(sol)
<<<<<<< HEAD
=======
            history = db.execute(text('SELECT historial_json FROM crm_solicitud_seguimiento WHERE solicitud_id=:id'), {'id': sol.id}).scalar()
            detail.historial = [
                {key: item[key] for key in ('fecha', 'accion', 'estadoAnterior', 'estadoNuevo', 'cambios') if key in item}
                for item in (history or [])
            ]
>>>>>>> c38899b21197de7c058099c65ab93661eecfa763
            if sol.estado == EstadoSolicitudActualizacionEnum.PENDIENTE:
                seguimiento = self._get_observaciones(db, sol.id)
                if seguimiento:
                    detail.correccion_pendiente = CorreccionPendienteSchema(
                        version=seguimiento["updated_at"],
                        campos=self._campos_observados(seguimiento),
                    )
            result.append(detail)
        return result

    @staticmethod
    def _get_observaciones(db: Session, solicitud_id: int):
        return db.execute(
            text("""
                SELECT campos_json, historial_json, updated_at
                FROM crm_solicitud_seguimiento
                WHERE solicitud_id = :id AND crm_estado = 'OBSERVADA'
            """),
            {"id": solicitud_id},
        ).mappings().first()

    @staticmethod
    def _campos_observados(seguimiento):
        return [
            campo for campo in seguimiento["campos_json"]
            if campo["estado"] == "OBSERVADO" and campo["permitirEdicion"]
        ]

    def reenviar_correcciones_proveedor(
        self,
        db: Session,
        solicitud_id: int,
        proveedor_id: int,
        email: str,
        version: datetime,
        cambios: dict,
    ) -> None:
        solicitud = (
            db.query(SolicitudActualizacionIdentidad)
            .filter_by(id=solicitud_id, proveedor_id=proveedor_id)
            .with_for_update()
            .first()
        )
        if not solicitud:
            raise HTTPException(status_code=404, detail="Solicitud no encontrada.")
        if solicitud.estado != EstadoSolicitudActualizacionEnum.PENDIENTE:
            raise HTTPException(status_code=409, detail="La solicitud cambió. Actualiza su estado.")
        seguimiento = self._get_observaciones(db, solicitud.id)
        if not seguimiento or version != seguimiento["updated_at"]:
            raise HTTPException(status_code=409, detail="La revisión cambió. Actualiza el estado de la solicitud.")
        campos = self._campos_observados(seguimiento)
        if not campos or set(cambios) != {campo["id"] for campo in campos}:
            raise HTTPException(status_code=422, detail="Envía únicamente los campos y documentos observados.")

        docs = {f"doc_{doc.id}": doc for doc in solicitud.documentos}
        now = datetime.now()
<<<<<<< HEAD
=======
        evidence = []
>>>>>>> c38899b21197de7c058099c65ab93661eecfa763
        for campo in campos:
            key = campo["id"]
            value = cambios[key]
            if key in docs:
                if not hasattr(value, "file"):
                    raise HTTPException(status_code=422, detail="Adjunta un archivo para cada documento observado.")
                doc = docs[key]
<<<<<<< HEAD
                doc.contenido_pdf, doc.mime_type = read_document_file_bytes(value)
=======
                if not doc.contenido_pdf:
                    raise HTTPException(409, 'No se encontró el archivo original para conservar su historial. Contacta con soporte.')
                previous_content = doc.contenido_pdf
                previous_hash = hashlib.sha256(previous_content).hexdigest()
                content, mime = read_document_file_bytes(value)
                db.execute(text("""
                    INSERT INTO identity_document_revisions
                        (solicitud_id,documento_id,author_usuario_id,revision,filename,mime_type,content)
                    VALUES (:sid,:did,:uid,:revision,:filename,:mime,:content)
                    ON CONFLICT (documento_id,revision) DO NOTHING
                """), {'sid': solicitud.id, 'did': doc.id, 'uid': solicitud.proveedor.usuario_id,
                       'revision': version, 'filename': doc.nombre_archivo, 'mime': doc.mime_type,
                       'content': previous_content})
                doc.contenido_pdf, doc.mime_type = content, mime
>>>>>>> c38899b21197de7c058099c65ab93661eecfa763
                doc.nombre_archivo = (value.filename or doc.nombre_archivo)[:100]
                doc.ruta_archivo = None
                doc.estado = EstadoDocumentoEnum.PENDIENTE
                doc.verificado = False
                doc.verificado_por = None
                doc.fecha_verificacion = None
                doc.observaciones = None
                doc.updated_at = now
                value = doc.nombre_archivo
            elif key == "ruc" and isinstance(value, str):
                value = value.strip()
                if len(value) != 13 or not validate(value):
                    raise HTTPException(status_code=422, detail="Ingresa un RUC válido de 13 dígitos.")
                self._validate_ruc_unique_in_proveedores(db, value, exclude_proveedor_id=proveedor_id)
                solicitud.pre_ruc = value
            elif key == "razon_social" and isinstance(value, str) and 1 <= len(value.strip()) <= 255:
                value = value.strip()
                solicitud.pre_razon_social = value
            else:
                raise HTTPException(status_code=422, detail="Revisa el valor del campo observado.")
<<<<<<< HEAD
=======
            evidence.append({'campo': key, 'anterior': campo.get('valorActual'), 'nuevo': value,
                **({'sha256_anterior': previous_hash, 'sha256_nuevo': hashlib.sha256(docs[key].contenido_pdf).hexdigest()} if key in docs else {})})
>>>>>>> c38899b21197de7c058099c65ab93661eecfa763
            campo.update(valorActual=value, estado="PENDIENTE", motivoObservacion=None, permitirEdicion=False)

        solicitud.motivo_rechazo = None
        solicitud.updated_at = now
        historial = seguimiento["historial_json"]
        historial.append({
            "id": f"HIST-{uuid4()}",
            "fecha": now.isoformat(),
            "responsable": email,
            "rol": "SOLICITANTE",
            "accion": "Reenvío de correcciones",
<<<<<<< HEAD
=======
            "cambios": evidence,
>>>>>>> c38899b21197de7c058099c65ab93661eecfa763
            "estadoAnterior": "OBSERVADA",
            "estadoNuevo": "CORREGIDA",
        })
        db.execute(
            text("""
                UPDATE crm_solicitud_seguimiento
                SET crm_estado = 'CORREGIDA', campos_json = CAST(:campos AS jsonb),
                    historial_json = CAST(:historial AS jsonb), updated_at = NOW()
                WHERE solicitud_id = :id
            """),
            {
                "id": solicitud.id,
                "campos": json.dumps(seguimiento["campos_json"]),
                "historial": json.dumps(historial),
            },
        )
<<<<<<< HEAD
=======
        enqueue_business_email(db, solicitud.proveedor.usuario_id, email, 'corrections_received',
            solicitud.id, revision=version.isoformat())
>>>>>>> c38899b21197de7c058099c65ab93661eecfa763
        db.commit()

    def get_document_bytes(
        self,
        db: Session, solicitud_id: int, documento_id: int
    ) -> tuple[bytes, str, str]:
        """
        Retorna (contenido_bytes, mime_type, nombre_archivo) del documento
        staging perteneciente a la solicitud indicada.
        """
        doc = db.query(Documento).filter(
            Documento.id == documento_id,
            Documento.solicitud_actualizacion_id == solicitud_id,
        ).first()
        if not doc or not doc.contenido_pdf:
            raise SolicitudNotFoundError(
                f"Documento {documento_id} no encontrado en la solicitud {solicitud_id}."
            )
        return doc.contenido_pdf, doc.mime_type, doc.nombre_archivo


def get_identity_update_service() -> IIdentityUpdateService:
    return IdentityUpdateService(ManualIdentityValidationProvider())
