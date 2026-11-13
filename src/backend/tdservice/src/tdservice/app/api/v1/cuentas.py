import json

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile, status
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.exceptions import BussinesException
from tdservice.app.core.permissions import AccionCLAD, has_permission
from tdservice.app.core.security import get_current_user
from tdservice.app.utils.audit_log import record_audit_log
from tdservice.app.models.Cuenta import Cuenta
from tdservice.app.models.enums import EstadoCuentaEnum, TipoCuentaEnum
from tdservice.app.models.Usuario import Usuario
from tdservice.app.repository import banco_repository, cuenta_repository
from tdservice.app.schemas.request.transaccion import CuentaCreateRequest
from tdservice.app.schemas.response.identity_update import (
    SolicitudActualizacionDetailSchema,
)
from tdservice.app.schemas.response.transaccion import (
    CuentaParaPagoResponse,
    CuentaResponse,
)
from tdservice.app.services.identity_update_service import get_identity_update_service
from tdservice.app.services.interfaces.identity_update_service import (
    IIdentityUpdateService,
)

router = APIRouter(prefix="/cuentas", tags=["Cuentas Bancarias"])


def _has_cuentas_admin_permission(user: Usuario, accion: AccionCLAD) -> bool:
    roles = getattr(user, "roles", None) or []
    active_roles = [r.rol for r in roles if getattr(r, "activo", False)]
    return any(
        has_permission(rol, "mesa_ayuda", accion) or has_permission(rol, "mi_negocio", accion)
        for rol in active_roles
    )


@router.get(
    "/usuario/{usuario_id}",
    response_model=list[CuentaResponse],
    summary="Listar cuentas de un usuario",
)
def get_by_usuario(
    usuario_id: int,
    incluir_pendientes: bool = False,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    if usuario_id != current_user.id:
        raise BussinesException(
            detail="No autorizado para ver las cuentas de este usuario",
            status_code=status.HTTP_403_FORBIDDEN,
        )
    if incluir_pendientes:
        return cuenta_repository.get_by_usuario_id_todos_estados(db, usuario_id)
    return cuenta_repository.get_by_usuario_id(db, usuario_id)


@router.get(
    "/proveedor/{proveedor_id}",
    response_model=list[CuentaParaPagoResponse],
    summary="Listar cuentas bancarias de un proveedor (para pagarle)",
    description=(
        "Cualquier usuario autenticado puede consultarlo -- es la info que "
        "el cliente necesita para transferirle a este negocio antes de "
        "tener una transacción propia con él, igual que un negocio real "
        "comparte su cuenta con cualquiera que quiera pagarle. Por eso la "
        "respuesta expone solo lo necesario para pagar/verificar al "
        "titular (ver CuentaParaPagoResponse), nunca el email ni el "
        "usuario_id interno de la cuenta."
    ),
)
def get_by_proveedor(
    proveedor_id: int,
    incluir_pendientes: bool = False,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    allow_pending = False
    if incluir_pendientes:
        prov = getattr(current_user, "proveedor_operado", None)
        is_owner = prov is not None and getattr(prov, "id", None) == proveedor_id
        if is_owner or _has_cuentas_admin_permission(current_user, AccionCLAD.LISTAR):
            allow_pending = True
    return cuenta_repository.get_by_proveedor_id(
        db, proveedor_id, incluir_pendientes=allow_pending
    )


@router.get(
    "/{cuenta_id}",
    response_model=CuentaResponse,
    summary="Obtener cuenta por ID",
)
def get_by_id(
    cuenta_id: int,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    cuenta = cuenta_repository.get_by_id(db, cuenta_id)
    if not cuenta:
        raise BussinesException(
            detail="Cuenta no encontrada", status_code=status.HTTP_404_NOT_FOUND
        )
    if cuenta.usuario_id != current_user.id and not _has_cuentas_admin_permission(
        current_user, AccionCLAD.LISTAR
    ):
        raise BussinesException(
            detail="No autorizado para ver esta cuenta",
            status_code=status.HTTP_403_FORBIDDEN,
        )
    return cuenta


@router.post(
    "/",
    response_model=CuentaResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Registrar cuenta bancaria para el usuario autenticado (clientes)",
    description=(
        "Solo para clientes: la cuenta queda ACTIVA de inmediato. Los proveedores "
        "deben usar POST /cuentas/verificacion -- una cuenta de negocio siempre "
        "exige un documento de respaldo y revisión de admin antes de poder usarse "
        "para cobrar/retirar."
    ),
)
def create(
    data: CuentaCreateRequest,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    if current_user.proveedor_operado:
        raise BussinesException(
            detail=(
                "Los proveedores deben registrar cuentas bancarias mediante "
                "POST /cuentas/verificacion, con el documento de respaldo."
            ),
            status_code=status.HTTP_400_BAD_REQUEST,
        )

    banco = banco_repository.get_by_id(db, data.banco_id)
    if not banco:
        raise BussinesException(
            detail="Banco no encontrado", status_code=status.HTTP_404_NOT_FOUND
        )

    existing = cuenta_repository.get_by_numero_cuenta(db, data.numero_cuenta)
    if existing:
        raise BussinesException(
            detail="El número de cuenta ya está registrado",
            status_code=status.HTTP_409_CONFLICT,
        )

    cuenta = Cuenta(
        banco_id=data.banco_id,
        usuario_id=current_user.id,
        numero_cuenta=data.numero_cuenta,
        tipo_cuenta=TipoCuentaEnum(data.tipo_cuenta),
        nombre_titular=data.nombre_titular,
        ci_ruc=data.ci_ruc,
        email=data.email,
    )
    cuenta_guardada = cuenta_repository.save(db, cuenta)
    # Refrescar y volver a consultar para incluir la relación banco
    from sqlalchemy.orm import selectinload
    cuenta_con_banco = (
        db.query(Cuenta)
        .options(selectinload(Cuenta.banco))
        .filter(Cuenta.id == cuenta_guardada.id)
        .first()
    )
    return cuenta_con_banco


@router.post(
    "/verificacion",
    response_model=SolicitudActualizacionDetailSchema,
    status_code=status.HTTP_201_CREATED,
    summary="Registrar cuenta bancaria de negocio (proveedor, requiere verificación)",
    description=(
        "Solo para proveedores que ya completaron Nivel 1. Registra una cuenta "
        "bancaria adicional junto con su certificado de respaldo -- la cuenta "
        "queda PENDIENTE_VERIFICACION (no se puede usar para cobrar/retirar) "
        "hasta que un admin la revisa en el mismo panel donde se aprueban "
        "RUC/cédula. Acepta multipart: campo 'payload' (JSON) + el archivo."
    ),
)
def create_cuenta_verificacion(
    payload: str = Form(
        ...,
        description=(
            'JSON: {"banco_id": 1, "numero_cuenta": "...", "tipo_cuenta": '
            '"CORRIENTE"|"AHORROS", "nombre_titular": "...", "ci_ruc": "...", '
            '"email": "..."}'
        ),
    ),
    documento_cert_bancario: list[UploadFile] = File(
        default=[], description="Certificado bancario  (obligatorio)"
    ),
    db: Session = Depends(get_db),
    identity_update_service: IIdentityUpdateService = Depends(get_identity_update_service),
    current_user: Usuario = Depends(get_current_user),
):
    proveedor = current_user.proveedor_operado
    if not proveedor:
        raise BussinesException(
            detail="Este endpoint es solo para proveedores.",
            status_code=status.HTTP_403_FORBIDDEN,
        )

    try:
        data = json.loads(payload)
        banco_id = data["banco_id"]
        numero_cuenta = data["numero_cuenta"]
        tipo_cuenta = TipoCuentaEnum(data["tipo_cuenta"])
        nombre_titular = data["nombre_titular"]
        ci_ruc = data["ci_ruc"]
        email = data.get("email") or None
    except (json.JSONDecodeError, KeyError, ValueError) as e:
        raise HTTPException(status_code=422, detail=f"Payload JSON inválido: {e!s}")

    return identity_update_service.submit_verificacion_cuenta(
        db=db,
        proveedor_id=proveedor.id,
        banco_id=banco_id,
        numero_cuenta=numero_cuenta,
        tipo_cuenta=tipo_cuenta,
        nombre_titular=nombre_titular,
        ci_ruc=ci_ruc,
        documento_cert_bancario=documento_cert_bancario,
        email=email,
    )


@router.delete(
    "/{cuenta_id}",
    status_code=status.HTTP_204_NO_CONTENT,
    summary="Desactivar cuenta bancaria",
)
def deactivate(
    cuenta_id: int,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    cuenta = cuenta_repository.get_by_id(db, cuenta_id)
    if not cuenta:
        raise BussinesException(
            detail="Cuenta no encontrada", status_code=status.HTTP_404_NOT_FOUND
        )
    is_admin = cuenta.usuario_id != current_user.id and _has_cuentas_admin_permission(
        current_user, AccionCLAD.ACTUALIZAR
    )
    if cuenta.usuario_id != current_user.id and not is_admin:
        raise BussinesException(
            detail="No autorizado para desactivar esta cuenta",
            status_code=status.HTTP_403_FORBIDDEN,
        )
    if is_admin:
        record_audit_log(
            db,
            usuario_id=current_user.id,
            accion="ADMIN_DESACTIVAR_CUENTA_BANCARIA",
            tabla_afectada="cuentas",
            registro_id=cuenta.id,
        )
    cuenta_repository.deactivate(db, cuenta)


@router.patch(
    "/{cuenta_id}",
    response_model=CuentaResponse,
    summary="Actualizar cuenta bancaria",
)
def update(
    cuenta_id: int,
    data: CuentaCreateRequest,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    cuenta = cuenta_repository.get_by_id(db, cuenta_id)
    if not cuenta:
        raise BussinesException(detail="Cuenta no encontrada", status_code=status.HTTP_404_NOT_FOUND)
    is_admin = cuenta.usuario_id != current_user.id and _has_cuentas_admin_permission(
        current_user, AccionCLAD.ACTUALIZAR
    )
    if cuenta.usuario_id != current_user.id and not is_admin:
        raise BussinesException(detail="No autorizado para editar esta cuenta", status_code=status.HTTP_403_FORBIDDEN)
    # PENDIENTE_VERIFICACION incluye a ACTIVO en el candado, no solo a este
    # último: esa cuenta ya tiene un certificado bancario adjunto
    # (submit_verificacion_cuenta) que un admin va a revisar contra
    # numero_cuenta/nombre_titular/ci_ruc. Si este PATCH genérico los dejaba
    # cambiar mientras tanto, el admin terminaba aprobando datos distintos a
    # los que respalda el documento que realmente miró.
    if current_user.proveedor_operado and cuenta.estado in (
        EstadoCuentaEnum.ACTIVO,
        EstadoCuentaEnum.PENDIENTE_VERIFICACION,
    ):
        raise BussinesException(
            detail=(
                "Esta cuenta ya fue verificada o está en revisión y no se puede "
                "editar. Si cambió tu información bancaria, registra una cuenta "
                "nueva."
            ),
            status_code=status.HTTP_400_BAD_REQUEST,
        )
    cuenta.banco_id = data.banco_id
    cuenta.numero_cuenta = data.numero_cuenta
    cuenta.tipo_cuenta = TipoCuentaEnum(data.tipo_cuenta)
    cuenta.nombre_titular = data.nombre_titular
    cuenta.ci_ruc = data.ci_ruc
    cuenta.email = data.email
    if is_admin:
        record_audit_log(
            db,
            usuario_id=current_user.id,
            accion="ADMIN_EDITAR_CUENTA_BANCARIA",
            tabla_afectada="cuentas",
            registro_id=cuenta.id,
        )
    return cuenta_repository.save(db, cuenta)
