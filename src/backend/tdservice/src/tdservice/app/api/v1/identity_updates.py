"""
Endpoints para el flujo de actualización diferida de documentos de identidad.

Rutas usuario:
  POST /identity-updates/customer/{cliente_id}   → Enviar solicitud de actualización (Cliente)
  POST /identity-updates/provider/{proveedor_id} → Enviar solicitud de actualización (Proveedor)
  GET  /identity-updates/my/customer             → Mis solicitudes como cliente
  GET  /identity-updates/my/provider             → Mis solicitudes como proveedor

Rutas administrador:
  GET  /identity-updates/admin/pending           → Listar solicitudes PENDIENTES
  GET  /identity-updates/admin/all               → Listar todas (filtro opcional por estado)
  GET  /identity-updates/admin/{id}              → Detalle de solicitud
  GET  /identity-updates/admin/{id}/document/{doc_id} → Descargar documento staging
  POST /identity-updates/admin/{id}/approve      → Aprobar solicitud
  POST /identity-updates/admin/{id}/reject       → Rechazar solicitud con motivo
"""
import json
import logging
import re
from datetime import date, datetime

from fastapi import (
    APIRouter,
    BackgroundTasks,
    Depends,
    File,
    Form,
    HTTPException,
    Request,
    Response,
    UploadFile,
    status,
)
from sqlalchemy import text
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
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
from tdservice.app.core.permissions import AccionCLAD
from tdservice.app.core.security import get_current_user, require_permission
from tdservice.app.models import Usuario
from tdservice.app.models.Cliente import Cliente
from tdservice.app.models.enums import (
    EstadoSolicitudActualizacionEnum,
    SexoEnum,
    TipoCuentaEnum,
    TipoDocumentoEnum,
    TipoPersonaEnum,
    TiposIdentificacionEnum,
)
from tdservice.app.models.Proveedor import Proveedor
from tdservice.app.schemas.request.identity_update import (
    RechazarSolicitudRequest,
    TipoPersonaIdentidadEnum,
)
from tdservice.app.schemas.response.identity_update import (
    SolicitudActualizacionDetailSchema,
)
from tdservice.app.services.identity_update_service import get_identity_update_service
from tdservice.app.services.interfaces.identity_update_service import (
    IIdentityUpdateService,
)

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/identity-updates", tags=["Identity Updates"])


def _safe_content_disposition_filename(filename: str | None) -> str:
    """Limpia un nombre de archivo (controlado por quien lo subió) antes de
    interpolarlo en un header Content-Disposition: sin CR/LF no se puede
    inyectar headers adicionales, y sin comillas dobles no se puede escapar
    del atributo filename=\"...\"."""
    sanitized = re.sub(r'[\r\n"]', "", filename or "").strip()
    return sanitized or "documento"


# ── Dependencias ──────────────────────────────────────────────────────────────
# Las rutas admin usan la matriz de permisos CLAD (recurso "mesa_ayuda"), la
# misma que ya protege el resto de la consola de soporte -- no un chequeo de
# rol hardcodeado. Esto habilita tanto a ADMINISTRADOR como a SOPORTE_VENTAS,
# que ya tienen ese permiso en core/permissions.py.


def _get_cliente_for_user(
    cliente_id: int,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
) -> Cliente:
    cliente = db.query(Cliente).filter(Cliente.id == cliente_id).first()
    if not cliente:
        raise HTTPException(status_code=404, detail="Cliente no encontrado")
    if cliente.usuario_id != current_user.id:
        raise HTTPException(status_code=403, detail="No tienes permiso sobre este perfil")
    return cliente


def _get_proveedor_for_user(
    proveedor_id: int,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
) -> Proveedor:
    proveedor = db.query(Proveedor).filter(Proveedor.id == proveedor_id).first()
    if not proveedor:
        raise HTTPException(status_code=404, detail="Proveedor no encontrado")
    if proveedor.usuario_id != current_user.id:
        raise HTTPException(status_code=403, detail="No tienes permiso sobre este perfil")
    return proveedor


def _map_exception(exc: Exception) -> HTTPException:
    if isinstance(exc, PendingIdentityUpdateError):
        return HTTPException(status_code=409, detail=exc.message)
    if isinstance(exc, InvalidIdentificationNumberError):
        return HTTPException(status_code=422, detail=exc.message)
    if isinstance(exc, MissingRequiredDocumentsError):
        return HTTPException(status_code=422, detail=exc.message)
    if isinstance(exc, (InvalidFileTypeError, FileTooLargeError)):
        return HTTPException(status_code=422, detail=exc.message)
    if isinstance(exc, SolicitudNotFoundError):
        return HTTPException(status_code=404, detail=exc.message)
    if isinstance(exc, InvalidSolicitudStateError):
        return HTTPException(status_code=409, detail=exc.message)
    if isinstance(exc, DatabaseError):
        return HTTPException(status_code=500, detail=exc.message)
    return HTTPException(status_code=500, detail="Error inesperado")


# ── Endpoints de usuario ──────────────────────────────────────────────────────

@router.post(
    "/customer/{cliente_id}",
    response_model=SolicitudActualizacionDetailSchema,
    status_code=status.HTTP_201_CREATED,
    summary="Enviar solicitud de actualización de identidad (Cliente)",
    description=(
        "Envía un nuevo número/tipo de identificación junto con documentos de respaldo. "
        "Se auto-aprueba en el mismo request si pasa los gates automáticos "
        "(checksum, unicidad, edad, documentos requeridos, magic-bytes de archivo). "
        "Acepta multipart: campo 'payload' (JSON) + archivos 'documentos'."
    ),
)
async def submit_cliente_identity_update(
    cliente_id: int,
    payload: str = Form(
        ...,
        description=(
            'JSON: {"tipo_persona": "NATURAL"|"JURIDICA"|"EXTRANJERO_NO_NACIONALIZADO"'
            '|"EXTRANJERO_NACIONALIZADO", "numero_identificacion": "...", '
            '"fecha_nacimiento": "YYYY-MM-DD", '
            '"primer_nombre": "...", "segundo_nombre": "...", '
            '"apellido_paterno": "...", "apellido_materno": "...", "sexo": "M"|"F", '
            '"tipo_identificacion_representante": "CEDULA"|"RUC", '
            '"numero_identificacion_representante": "...", "primer_nombre_representante": "...", '
            '"segundo_nombre_representante": "...", "apellido_paterno_representante": "...", '
            '"apellido_materno_representante": "...", "fecha_nacimiento_representante": "YYYY-MM-DD", '
            '"sexo_representante": "M"|"F", "fecha_constitucion": "YYYY-MM-DD"} '
            '-- los campos *_representante y fecha_constitucion solo se usan cuando '
            'tipo_persona=JURIDICA; primer_nombre/apellido_paterno/sexo son obligatorios '
            'cuando NO es JURIDICA.'
        ),
    ),
    documentos: list[UploadFile] = File(
        default=[],
        description="Documento de identidad (cédula/pasaporte, o cédula del representante si es Jurídica)",
    ),
    documento_ruc: list[UploadFile] = File(
        default=[], description="Documento del RUC (solo Jurídica)"
    ),
    db: Session = Depends(get_db),
    identity_update_service: IIdentityUpdateService = Depends(get_identity_update_service),
    cliente: Cliente = Depends(_get_cliente_for_user),
    *,
    background_tasks: BackgroundTasks,
):
    try:
        data = json.loads(payload)
        tipo_persona_identidad = TipoPersonaIdentidadEnum(data["tipo_persona"])
        numero_id = str(data["numero_identificacion"]).strip().upper()
        fecha_nacimiento_raw = data.get("fecha_nacimiento")
        fecha_nacimiento = date.fromisoformat(fecha_nacimiento_raw) if fecha_nacimiento_raw else None

        primer_nombre = data.get("primer_nombre")
        segundo_nombre = data.get("segundo_nombre")
        apellido_paterno = data.get("apellido_paterno")
        apellido_materno = data.get("apellido_materno")
        sexo_raw = data.get("sexo")
        sexo = SexoEnum(sexo_raw) if sexo_raw else None

        tipo_id_rep_raw = data.get("tipo_identificacion_representante")
        tipo_id_representante = TiposIdentificacionEnum(tipo_id_rep_raw) if tipo_id_rep_raw else None
        numero_id_representante = data.get("numero_identificacion_representante")
        primer_nombre_representante = data.get("primer_nombre_representante")
        segundo_nombre_representante = data.get("segundo_nombre_representante")
        apellido_paterno_representante = data.get("apellido_paterno_representante")
        apellido_materno_representante = data.get("apellido_materno_representante")
        fecha_nacimiento_rep_raw = data.get("fecha_nacimiento_representante")
        fecha_nacimiento_representante = (
            date.fromisoformat(fecha_nacimiento_rep_raw) if fecha_nacimiento_rep_raw else None
        )
        sexo_rep_raw = data.get("sexo_representante")
        sexo_representante = SexoEnum(sexo_rep_raw) if sexo_rep_raw else None

        fecha_constitucion_raw = data.get("fecha_constitucion")
        fecha_constitucion = (
            date.fromisoformat(fecha_constitucion_raw) if fecha_constitucion_raw else None
        )
    except (json.JSONDecodeError, KeyError, ValueError) as e:
        raise HTTPException(
            status_code=422,
            detail=f"Payload inválido: {e!s}. Esperado: {{tipo_persona, numero_identificacion}}",
        )

    docs_map: dict[TipoDocumentoEnum, list] = {}
    if tipo_persona_identidad == TipoPersonaIdentidadEnum.JURIDICA:
        for f in (documento_ruc or []):
            docs_map.setdefault(TipoDocumentoEnum.RUC_DOC, []).append(f)
    for f in (documentos or []):
        docs_map.setdefault(TipoDocumentoEnum.COPIA_CEDULA, []).append(f)

    try:
        return identity_update_service.submit_actualizacion_cliente(
            db=db,
            cliente_id=cliente_id,
            tipo_persona_identidad=tipo_persona_identidad,
            numero_identificacion=numero_id,
            documentos=docs_map,
            fecha_nacimiento=fecha_nacimiento,
            primer_nombre=primer_nombre,
            segundo_nombre=segundo_nombre,
            apellido_paterno=apellido_paterno,
            apellido_materno=apellido_materno,
            sexo=sexo,
            fecha_constitucion=fecha_constitucion,
            tipo_identificacion_representante=tipo_id_representante,
            numero_identificacion_representante=numero_id_representante,
            primer_nombre_representante=primer_nombre_representante,
            segundo_nombre_representante=segundo_nombre_representante,
            apellido_paterno_representante=apellido_paterno_representante,
            apellido_materno_representante=apellido_materno_representante,
            fecha_nacimiento_representante=fecha_nacimiento_representante,
            sexo_representante=sexo_representante,
            background_tasks=background_tasks,
        )
    except HTTPException:
        raise
    except Exception as exc:
        raise _map_exception(exc)


@router.post(
    "/provider/{proveedor_id}",
    response_model=SolicitudActualizacionDetailSchema,
    status_code=status.HTTP_201_CREATED,
    summary="Enviar solicitud de actualización de identidad (Proveedor)",
    description=(
        "Nivel 1 del registro por niveles: envía RUC, razón social y fecha de "
        "inicio de actividad comercial (siempre obligatorios), y los documentos "
        "de respaldo RUC, cédula y 4 fotos del local físico del negocio (el "
        "nombramiento del representante legal es opcional). Cuando el tipo de "
        "persona (nuevo o ya vigente) es Jurídica, "
        "también son obligatorios pre_cedula (del representante) y sus datos "
        "completos. Para persona Natural sin cuenta bancaria aún, pre_cedula "
        "puede omitirse: se deriva de cuenta_ci_ruc (el titular de la cuenta "
        "es el proveedor mismo). "
        "Si el proveedor todavía no tiene ninguna cuenta bancaria registrada, "
        "también son obligatorios los datos de la cuenta y su certificado bancario "
        "-- se crean juntos, pendientes de verificación, para que nunca queden "
        "desconectados. "
        "Los datos quedan en staging PENDIENTE hasta la revisión del administrador. "
        "Acepta multipart: campo 'payload' (JSON) + archivos por tipo de documento."
    ),
)
async def submit_proveedor_identity_update(
    proveedor_id: int,
    background_tasks: BackgroundTasks,
    payload: str = Form(
        ...,
        description=(
            'JSON: {"pre_ruc": "...", "pre_cedula": "...", "pre_razon_social": "...", '
            '"pre_fecha_inicio_actividad_comercial": "YYYY-MM-DD", "pre_tipo_persona": "N"|"J", '
            '"primer_nombre_representante": "...", "segundo_nombre_representante": "...", '
            '"apellido_paterno_representante": "...", "apellido_materno_representante": "...", '
            '"fecha_nacimiento_representante": "YYYY-MM-DD", "sexo_representante": "M"|"F", '
            '"cuenta_banco_id": 1, "cuenta_numero_cuenta": "...", "cuenta_tipo_cuenta": '
            '"CORRIENTE"|"AHORROS", "cuenta_nombre_titular": "...", "cuenta_ci_ruc": "...", '
            '"cuenta_email": "..."} '
            '-- pre_ruc/pre_razon_social son obligatorios siempre; pre_cedula es '
            'obligatorio salvo persona Natural sin cuenta bancaria aún (ahí se deriva '
            'de cuenta_ci_ruc); los campos *_representante solo se usan cuando el '
            'tipo de persona es J; los campos cuenta_* solo son obligatorios si el '
            'proveedor todavía no tiene ninguna cuenta bancaria registrada.'
        ),
    ),

    documento_ruc: list[UploadFile] = File(default=[], description="PDF del RUC activo"),
    documento_cedula: list[UploadFile] = File(default=[], description="Foto(s) de la cédula"),
    documento_cert_bancario: list[UploadFile] = File(
        default=[], description="PDF de certificado bancario (solo si aún no hay cuenta registrada)"
    ),
    documento_nombramiento: list[UploadFile] = File(
        default=[], description="PDF/imagen del nombramiento del representante legal (opcional, solo Jurídica)"
    ),
    documento_fotos_establecimiento: list[UploadFile] = File(
        default=[], description="4 fotos del local físico del negocio (obligatorias)"
    ),
    db: Session = Depends(get_db),
    identity_update_service: IIdentityUpdateService = Depends(get_identity_update_service),
    proveedor: Proveedor = Depends(_get_proveedor_for_user),
):
    try:
        data = json.loads(payload)
        pre_ruc = data.get("pre_ruc") or None
        pre_cedula = data.get("pre_cedula") or None
        pre_razon_social = data.get("pre_razon_social") or None
        fecha_creacion_raw = data.get("pre_fecha_inicio_actividad_comercial")
        pre_fecha_inicio_actividad_comercial = date.fromisoformat(fecha_creacion_raw) if fecha_creacion_raw else None
        pre_tipo_persona_raw = data.get("pre_tipo_persona") or None
        pre_tipo_persona = TipoPersonaEnum(pre_tipo_persona_raw) if pre_tipo_persona_raw else None

        primer_nombre_representante = data.get("primer_nombre_representante")
        segundo_nombre_representante = data.get("segundo_nombre_representante")
        apellido_paterno_representante = data.get("apellido_paterno_representante")
        apellido_materno_representante = data.get("apellido_materno_representante")
        fecha_nacimiento_rep_raw = data.get("fecha_nacimiento_representante")
        fecha_nacimiento_representante = (
            date.fromisoformat(fecha_nacimiento_rep_raw) if fecha_nacimiento_rep_raw else None
        )
        sexo_rep_raw = data.get("sexo_representante")
        sexo_representante = SexoEnum(sexo_rep_raw) if sexo_rep_raw else None

        cuenta_banco_id = data.get("cuenta_banco_id") or None
        cuenta_numero_cuenta = data.get("cuenta_numero_cuenta") or None
        cuenta_tipo_cuenta_raw = data.get("cuenta_tipo_cuenta") or None
        cuenta_tipo_cuenta = TipoCuentaEnum(cuenta_tipo_cuenta_raw) if cuenta_tipo_cuenta_raw else None
        cuenta_nombre_titular = data.get("cuenta_nombre_titular") or None
        cuenta_ci_ruc = data.get("cuenta_ci_ruc") or None
        cuenta_email = data.get("cuenta_email") or None
    except (json.JSONDecodeError, ValueError) as e:
        raise HTTPException(status_code=422, detail=f"Payload JSON inválido: {e!s}")

    docs_map: dict[TipoDocumentoEnum, list] = {}
    if documento_ruc:
        docs_map[TipoDocumentoEnum.RUC_DOC] = documento_ruc
    if documento_cedula:
        docs_map[TipoDocumentoEnum.COPIA_CEDULA] = documento_cedula
    if documento_cert_bancario:
        docs_map[TipoDocumentoEnum.CERT_BANCARIO] = documento_cert_bancario
    if documento_nombramiento:
        docs_map[TipoDocumentoEnum.NOMBRAMIENTO_REPRESENTANTE] = documento_nombramiento
    if documento_fotos_establecimiento:
        docs_map[TipoDocumentoEnum.FOTOS_ESTABLECIMIENTO] = documento_fotos_establecimiento

    try:
        result = identity_update_service.submit_actualizacion_proveedor(
            db=db,
            proveedor_id=proveedor_id,
            pre_ruc=pre_ruc,
            pre_cedula=pre_cedula,
            pre_razon_social=pre_razon_social,
            pre_fecha_inicio_actividad_comercial=pre_fecha_inicio_actividad_comercial,
            pre_tipo_persona=pre_tipo_persona,
            primer_nombre_representante=primer_nombre_representante,
            segundo_nombre_representante=segundo_nombre_representante,
            apellido_paterno_representante=apellido_paterno_representante,
            apellido_materno_representante=apellido_materno_representante,
            fecha_nacimiento_representante=fecha_nacimiento_representante,
            sexo_representante=sexo_representante,
            cuenta_banco_id=cuenta_banco_id,
            cuenta_numero_cuenta=cuenta_numero_cuenta,
            cuenta_tipo_cuenta=cuenta_tipo_cuenta,
            cuenta_nombre_titular=cuenta_nombre_titular,
            cuenta_ci_ruc=cuenta_ci_ruc,
            cuenta_email=cuenta_email,
            documentos=docs_map,
        )
        return result
    except HTTPException:
        raise
    except Exception as exc:
        raise _map_exception(exc)


@router.get(
    "/my/customer",
    response_model=list[SolicitudActualizacionDetailSchema],
    status_code=status.HTTP_200_OK,
    summary="Mis solicitudes de actualización (Cliente)",
)
def get_my_customer_solicitudes(
    db: Session = Depends(get_db),
    identity_update_service: IIdentityUpdateService = Depends(get_identity_update_service),
    current_user: Usuario = Depends(get_current_user),
):
    cliente = db.query(Cliente).filter(Cliente.usuario_id == current_user.id).first()
    if not cliente:
        raise HTTPException(status_code=404, detail="No tienes perfil de cliente")
    return identity_update_service.get_solicitudes_by_cliente(db, cliente.id)


@router.get(
    "/my/provider",
    response_model=list[SolicitudActualizacionDetailSchema],
    status_code=status.HTTP_200_OK,
    summary="Mis solicitudes de actualización (Proveedor)",
)
def get_my_provider_solicitudes(
    db: Session = Depends(get_db),
    identity_update_service: IIdentityUpdateService = Depends(get_identity_update_service),
    current_user: Usuario = Depends(get_current_user),
):
    proveedor = db.query(Proveedor).filter(Proveedor.usuario_id == current_user.id).first()
    if not proveedor:
        raise HTTPException(status_code=404, detail="No tienes perfil de proveedor")
    return identity_update_service.get_solicitudes_by_proveedor(db, proveedor.id)


@router.post(
    "/my/provider/{solicitud_id}/correcciones",
    status_code=status.HTTP_204_NO_CONTENT,
    summary="Reenviar campos observados de una solicitud propia",
)
async def reenviar_correcciones_proveedor(
    solicitud_id: int,
    request: Request,
<<<<<<< HEAD
=======
    background_tasks: BackgroundTasks,
>>>>>>> c38899b21197de7c058099c65ab93661eecfa763
    db: Session = Depends(get_db),
    identity_update_service: IIdentityUpdateService = Depends(get_identity_update_service),
    current_user: Usuario = Depends(get_current_user),
):
    proveedor = db.query(Proveedor).filter_by(usuario_id=current_user.id).first()
    if not proveedor:
        raise HTTPException(status_code=404, detail="No tienes perfil de proveedor")

    async with request.form() as form:
        items = form.multi_items()
        if len(items) != len(form):
            raise HTTPException(status_code=422, detail="Cada corrección debe enviarse una sola vez.")
        cambios = dict(items)
        try:
            version = datetime.fromisoformat(cambios.pop("version"))
        except (TypeError, ValueError, KeyError) as exc:
            raise HTTPException(status_code=422, detail="Actualiza el estado de la solicitud.") from exc
        try:
            identity_update_service.reenviar_correcciones_proveedor(
                db, solicitud_id, proveedor.id, current_user.email, version, cambios,
            )
        except (InvalidFileTypeError, InvalidIdentificationNumberError) as exc:
            raise HTTPException(status_code=422, detail=exc.message) from exc
        except FileTooLargeError as exc:
            raise HTTPException(status_code=413, detail=exc.message) from exc


# ── Endpoints de administrador ────────────────────────────────────────────────

@router.get(
    "/admin/pending",
    response_model=list[SolicitudActualizacionDetailSchema],
    status_code=status.HTTP_200_OK,
    summary="[Admin] Listar solicitudes PENDIENTES de revisión",
)
def admin_list_pending(
    skip: int = 0,
    limit: int = 50,
    db: Session = Depends(get_db),
    identity_update_service: IIdentityUpdateService = Depends(get_identity_update_service),
    admin: Usuario = Depends(require_permission("mesa_ayuda", AccionCLAD.LISTAR)),
):
    return identity_update_service.get_pending_solicitudes(db, skip=skip, limit=limit)


@router.get(
    "/admin/all",
    response_model=list[SolicitudActualizacionDetailSchema],
    status_code=status.HTTP_200_OK,
    summary="[Admin] Listar todas las solicitudes (con filtro opcional por estado)",
    description=(
        "Filtro opcional auto_aprobado: para auditar la cola de solicitudes "
        "de cliente que se auto-aprobaron sin revisión humana, usar "
        "?estado=APROBADO&auto_aprobado=true."
    ),
)
def admin_list_all(
    estado: EstadoSolicitudActualizacionEnum | None = None,
    auto_aprobado: bool | None = None,
    skip: int = 0,
    limit: int = 50,
    db: Session = Depends(get_db),
    identity_update_service: IIdentityUpdateService = Depends(get_identity_update_service),
    admin: Usuario = Depends(require_permission("mesa_ayuda", AccionCLAD.LISTAR)),
):
    return identity_update_service.get_all_solicitudes(
        db, estado=estado, auto_aprobado=auto_aprobado, skip=skip, limit=limit
    )


@router.get("/admin/account-counts")
def admin_account_counts(
    db: Session = Depends(get_db),
    admin: Usuario = Depends(require_permission("mesa_ayuda", AccionCLAD.LISTAR)),
):
    return {
        "clientes": db.query(Cliente).filter(Cliente.estado == "ACTIVO").count(),
        "negocios": db.query(Proveedor).filter(Proveedor.estado == "ACTIVO").count(),
    }


@router.get(
    "/admin/{solicitud_id}",
    response_model=SolicitudActualizacionDetailSchema,
    status_code=status.HTTP_200_OK,
    summary="[Admin] Detalle de una solicitud",
)
def admin_get_solicitud(
    solicitud_id: int,
    db: Session = Depends(get_db),
    identity_update_service: IIdentityUpdateService = Depends(get_identity_update_service),
    admin: Usuario = Depends(require_permission("mesa_ayuda", AccionCLAD.LISTAR)),
):
    try:
        return identity_update_service.get_solicitud_by_id(db, solicitud_id)
    except SolicitudNotFoundError as exc:
        raise HTTPException(status_code=404, detail=exc.message)


@router.get(
    "/admin/{solicitud_id}/document/{documento_id}",
    status_code=status.HTTP_200_OK,
    summary="[Admin] Descargar documento adjunto de una solicitud",
)
def admin_download_document(
    solicitud_id: int,
    documento_id: int,
    db: Session = Depends(get_db),
    identity_update_service: IIdentityUpdateService = Depends(get_identity_update_service),
    admin: Usuario = Depends(require_permission("mesa_ayuda", AccionCLAD.LISTAR)),
):
    try:
        content, mime_type, filename = identity_update_service.get_document_bytes(
            db, solicitud_id, documento_id
        )
    except SolicitudNotFoundError as exc:
        raise HTTPException(status_code=404, detail=exc.message)

    return Response(
        content=content,
        media_type=mime_type,
        headers={
            "Content-Disposition": (
                f'inline; filename="{_safe_content_disposition_filename(filename)}"'
            )
        },
    )


@router.post(
    "/admin/{solicitud_id}/approve",
    response_model=SolicitudActualizacionDetailSchema,
    status_code=status.HTTP_200_OK,
    summary="[Admin] Aprobar solicitud de actualización de identidad",
    description=(
        "Mueve los datos de los campos PRE_ a los campos oficiales del perfil "
        "y marca los documentos como VERIFICADO."
    ),
)
def admin_approve_solicitud(
    solicitud_id: int,
    background_tasks: BackgroundTasks,
    request: Request,
    db: Session = Depends(get_db),
    identity_update_service: IIdentityUpdateService = Depends(get_identity_update_service),
    admin: Usuario = Depends(require_permission("mesa_ayuda", AccionCLAD.ACTUALIZAR)),
):
    from tdservice.app.utils.audit_log import record_audit_log
    try:
        res = identity_update_service.approve_solicitud(
            db, solicitud_id, admin.id, background_tasks
        )
        record_audit_log(
            db,
            usuario_id=admin.id,
            accion="ADMIN_APROBAR_SOLICITUD_IDENTIDAD",
            tabla_afectada="solicitudes_actualizacion_identidad",
            registro_id=solicitud_id,
            request=request,
        )
        db.commit()
        return res
    except (SolicitudNotFoundError, InvalidSolicitudStateError) as exc:
        code = 404 if isinstance(exc, SolicitudNotFoundError) else 409
        raise HTTPException(status_code=code, detail=exc.message)
    except DatabaseError as exc:
        raise HTTPException(status_code=500, detail=exc.message)


@router.post(
    "/admin/{solicitud_id}/reject",
    response_model=SolicitudActualizacionDetailSchema,
    status_code=status.HTTP_200_OK,
    summary="[Admin] Rechazar solicitud de actualización de identidad",
    description=(
        "Descarta los documentos staging y cierra la solicitud en estado RECHAZADO. "
        "Se debe proporcionar un motivo de rechazo."
    ),
)
def admin_reject_solicitud(
    solicitud_id: int,
    body: RechazarSolicitudRequest,
    background_tasks: BackgroundTasks,
    request: Request,
    db: Session = Depends(get_db),
    identity_update_service: IIdentityUpdateService = Depends(get_identity_update_service),
    admin: Usuario = Depends(require_permission("mesa_ayuda", AccionCLAD.ACTUALIZAR)),
):
    from tdservice.app.utils.audit_log import record_audit_log
    try:
        res = identity_update_service.reject_solicitud(
            db, solicitud_id, admin.id, body.motivo_rechazo, background_tasks
        )
        record_audit_log(
            db,
            usuario_id=admin.id,
            accion="ADMIN_RECHAZAR_SOLICITUD_IDENTIDAD",
            tabla_afectada="solicitudes_actualizacion_identidad",
            registro_id=solicitud_id,
            request=request,
        )
        db.commit()
        return res
    except (SolicitudNotFoundError, InvalidSolicitudStateError) as exc:
        code = 404 if isinstance(exc, SolicitudNotFoundError) else 409
        raise HTTPException(status_code=code, detail=exc.message)
    except DatabaseError as exc:
        raise HTTPException(status_code=500, detail=exc.message)


@router.get('/admin/{solicitud_id}/document-versions')
def admin_document_versions(solicitud_id: int, db: Session=Depends(get_db),
    admin: Usuario=Depends(require_permission('mesa_ayuda',AccionCLAD.LISTAR))):
    return [dict(row) for row in db.execute(text("""
        SELECT id,documento_id,author_usuario_id,revision,filename,mime_type,created_at
        FROM identity_document_revisions WHERE solicitud_id=:sid ORDER BY id
    """),{'sid':solicitud_id}).mappings()]


@router.get('/admin/{solicitud_id}/document-version/{version_id}')
def admin_document_version(solicitud_id: int, version_id: int, db: Session=Depends(get_db),
    admin: Usuario=Depends(require_permission('mesa_ayuda',AccionCLAD.LISTAR))):
    row=db.execute(text("""
        SELECT filename,mime_type,content FROM identity_document_revisions
        WHERE solicitud_id=:sid AND id=:vid
    """),{'sid':solicitud_id,'vid':version_id}).mappings().first()
    if row is None:
        raise HTTPException(404,'Versión de documento no encontrada.')
    return Response(content=bytes(row['content']),media_type=row['mime_type'],headers={
        'Content-Disposition':f'attachment; filename="{_safe_content_disposition_filename(row["filename"])}"',
        'Cache-Control':'no-store',
    })
