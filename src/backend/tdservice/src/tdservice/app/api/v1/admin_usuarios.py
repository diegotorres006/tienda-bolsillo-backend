"""
Endpoints de administracion de usuarios internos (staff administrativo).

Protegidos con la matriz de permisos CLAD centralizada en
`tdservice.app.core.permissions`. Rol tipico con acceso completo:
ADMIN_SEGURIDAD. AUDITOR_SEGURIDAD tiene acceso de solo lectura (LISTAR).
"""


from fastapi import APIRouter, Depends, Query, Request, status
from tdservice.app.utils.audit_log import record_audit_log
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.permissions import AccionCLAD
from tdservice.app.core.security import require_permission
from tdservice.app.models.enums import RolUsuarioEnum
from tdservice.app.schemas.request.admin_usuario import (
    AdminUsuarioCreateRequest,
    AdminUsuarioRolesUpdateRequest,
)
from tdservice.app.schemas.response.usuario import (
    PaginatedUsuarioInternoResponse,
    UsuarioSchema,
)
from tdservice.app.services.admin_usuario_service import get_admin_usuario_service
from tdservice.app.services.interfaces.admin_usuario_service import IAdminUsuarioService

router = APIRouter(
    prefix="/admin/usuarios-internos", tags=["Administración de Usuarios Internos"]
)


@router.post(
    "",
    response_model=UsuarioSchema,
    status_code=status.HTTP_201_CREATED,
    summary="Crear un usuario interno (staff) con roles administrativos",
)
def crear_usuario_interno(
    data: AdminUsuarioCreateRequest,
    request: Request,
    db: Session = Depends(get_db),
    admin: object = Depends(require_permission("usuarios_internos", AccionCLAD.CREAR)),
    admin_usuario_service: IAdminUsuarioService = Depends(get_admin_usuario_service),
):
    res = admin_usuario_service.crear(db, data)
    record_audit_log(
        db,
        usuario_id=getattr(admin, "id", None),
        accion="ADMIN_CREAR_USUARIO_INTERNO",
        tabla_afectada="usuarios",
        registro_id=getattr(res, "id", None),
        request=request,
    )
    db.commit()
    return res


@router.get(
    "",
    response_model=PaginatedUsuarioInternoResponse,
    summary="Listar usuarios internos (staff), opcionalmente filtrados por rol",
)
def listar_usuarios_internos(
    page: int = Query(1, ge=1),
    limit: int = Query(20, ge=1, le=100),
    rol: RolUsuarioEnum | None = Query(None),
    db: Session = Depends(get_db),
    _: object = Depends(require_permission("usuarios_internos", AccionCLAD.LISTAR)),
    admin_usuario_service: IAdminUsuarioService = Depends(get_admin_usuario_service),
):
    return admin_usuario_service.listar(db, page, limit, rol)


@router.patch(
    "/{usuario_id}/roles",
    response_model=UsuarioSchema,
    summary="Actualizar los roles internos activos de un usuario",
)
def actualizar_roles(
    usuario_id: int,
    data: AdminUsuarioRolesUpdateRequest,
    request: Request,
    db: Session = Depends(get_db),
    admin: object = Depends(require_permission("usuarios_internos", AccionCLAD.ACTUALIZAR)),
    admin_usuario_service: IAdminUsuarioService = Depends(get_admin_usuario_service),
):
    res = admin_usuario_service.actualizar_roles(db, usuario_id, data)
    record_audit_log(
        db,
        usuario_id=getattr(admin, "id", None),
        accion="ADMIN_ACTUALIZAR_ROLES",
        tabla_afectada="usuarios_roles",
        registro_id=usuario_id,
        request=request,
    )
    db.commit()
    return res


@router.post(
    "/{usuario_id}/deshabilitar",
    response_model=UsuarioSchema,
    summary="Deshabilitar (suspender) un usuario interno",
)
def deshabilitar_usuario_interno(
    usuario_id: int,
    request: Request,
    db: Session = Depends(get_db),
    admin: object = Depends(require_permission("usuarios_internos", AccionCLAD.DESHABILITAR)),
    admin_usuario_service: IAdminUsuarioService = Depends(get_admin_usuario_service),
):
    res = admin_usuario_service.deshabilitar(db, usuario_id)
    record_audit_log(
        db,
        usuario_id=getattr(admin, "id", None),
        accion="ADMIN_DESHABILITAR_USUARIO",
        tabla_afectada="usuarios",
        registro_id=usuario_id,
        request=request,
    )
    db.commit()
    return res


@router.post(
    "/{usuario_id}/habilitar",
    response_model=UsuarioSchema,
    summary="Rehabilitar un usuario interno previamente deshabilitado",
)
def habilitar_usuario_interno(
    usuario_id: int,
    request: Request,
    db: Session = Depends(get_db),
    admin: object = Depends(require_permission("usuarios_internos", AccionCLAD.ACTUALIZAR)),
    admin_usuario_service: IAdminUsuarioService = Depends(get_admin_usuario_service),
):
    res = admin_usuario_service.habilitar(db, usuario_id)
    record_audit_log(
        db,
        usuario_id=getattr(admin, "id", None),
        accion="ADMIN_HABILITAR_USUARIO",
        tabla_afectada="usuarios",
        registro_id=usuario_id,
        request=request,
    )
    db.commit()
    return res
