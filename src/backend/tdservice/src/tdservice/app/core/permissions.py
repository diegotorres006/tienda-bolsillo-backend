"""
Matriz de permisos CLAD (Crear, Listar, Actualizar, Deshabilitar) por rol interno.

Fuente de verdad para autorizacion basada en roles administrativos/internos.
"""

import enum
from typing import TYPE_CHECKING

from fastapi import status

from tdservice.app.core.exceptions import BussinesException
from tdservice.app.models.enums import RolUsuarioEnum

if TYPE_CHECKING:
    from tdservice.app.models.Usuario import Usuario


class AccionCLAD(str, enum.Enum):
    CREAR = "CREAR"
    LISTAR = "LISTAR"
    ACTUALIZAR = "ACTUALIZAR"
    DESHABILITAR = "DESHABILITAR"


# No incluye CLIENTE_FINAL, PROVEEDOR, PARTNER ni el ADMINISTRADOR generico existente.
ROLES_INTERNOS: frozenset[RolUsuarioEnum] = frozenset(
    {
        RolUsuarioEnum.ADMIN_PLATAFORMA,
        RolUsuarioEnum.ADMIN_SEGURIDAD,
        RolUsuarioEnum.SOPORTE_VENTAS,
        RolUsuarioEnum.MARKETING,
        RolUsuarioEnum.CONTABILIDAD,
        RolUsuarioEnum.AUDITOR_SEGURIDAD,
        RolUsuarioEnum.ANALISTA_NEGOCIO,
    }
)

_CLAD_COMPLETO = {
    AccionCLAD.CREAR,
    AccionCLAD.LISTAR,
    AccionCLAD.ACTUALIZAR,
    AccionCLAD.DESHABILITAR,
}

ROLE_PERMISSIONS: dict[RolUsuarioEnum, dict[str, set[AccionCLAD]]] = {
    RolUsuarioEnum.ADMIN_PLATAFORMA: {
        "configuracion_sistema": set(_CLAD_COMPLETO),
        "catalogos": set(_CLAD_COMPLETO),
        "monitoreo": {AccionCLAD.LISTAR},
        "banners_publicidad": set(_CLAD_COMPLETO),
        "mesa_ayuda": {AccionCLAD.LISTAR, AccionCLAD.ACTUALIZAR},
        "mi_negocio": {AccionCLAD.LISTAR, AccionCLAD.ACTUALIZAR},
        "crm": {AccionCLAD.LISTAR, AccionCLAD.ACTUALIZAR},
        "suscripciones": {AccionCLAD.LISTAR},
        "bitacoras": {AccionCLAD.LISTAR},
    },
    RolUsuarioEnum.ADMINISTRADOR: {
        "banners_publicidad": set(_CLAD_COMPLETO),
        # La consola de soporte vive en el mismo perfil que los banners: sin
        # esto, la app le muestra la entrada y el backend le responde 403.
        "mesa_ayuda": {AccionCLAD.LISTAR, AccionCLAD.ACTUALIZAR},
        "mi_negocio": {AccionCLAD.LISTAR, AccionCLAD.ACTUALIZAR},
        "crm": {AccionCLAD.LISTAR, AccionCLAD.ACTUALIZAR},
        "suscripciones": {AccionCLAD.LISTAR, AccionCLAD.ACTUALIZAR},
        "pagos": {AccionCLAD.LISTAR, AccionCLAD.ACTUALIZAR},
        # Idem para la pantalla de parámetros de sistema: sin esto, la app
        # muestra la entrada y el backend responde 403 al listar/editar.
        "configuracion_sistema": {AccionCLAD.LISTAR, AccionCLAD.ACTUALIZAR},
    },
    RolUsuarioEnum.ADMIN_SEGURIDAD: {
        "usuarios_internos": set(_CLAD_COMPLETO),
        "roles_permisos": set(_CLAD_COMPLETO),
        "bitacoras": {AccionCLAD.LISTAR},
    },
    RolUsuarioEnum.SOPORTE_VENTAS: {
        "cliente_final": {AccionCLAD.LISTAR, AccionCLAD.ACTUALIZAR},
        "mi_negocio": {AccionCLAD.LISTAR, AccionCLAD.ACTUALIZAR},
        "crm": {AccionCLAD.LISTAR, AccionCLAD.ACTUALIZAR},
        "campanas": {AccionCLAD.LISTAR, AccionCLAD.ACTUALIZAR},
        "convenios": {AccionCLAD.LISTAR, AccionCLAD.ACTUALIZAR},
        "mesa_ayuda": {AccionCLAD.LISTAR, AccionCLAD.ACTUALIZAR},
        "suscripciones": {AccionCLAD.LISTAR, AccionCLAD.ACTUALIZAR},
        "pagos": {AccionCLAD.LISTAR},
    },
    RolUsuarioEnum.MARKETING: {
        "crm": {AccionCLAD.CREAR, AccionCLAD.LISTAR, AccionCLAD.ACTUALIZAR},
        "campanas": set(_CLAD_COMPLETO),
        "banners_publicidad": set(_CLAD_COMPLETO),
        "mi_negocio": {AccionCLAD.LISTAR, AccionCLAD.ACTUALIZAR},
        "mesa_ayuda": {AccionCLAD.LISTAR, AccionCLAD.ACTUALIZAR},
    },
    RolUsuarioEnum.CONTABILIDAD: {
        "suscripciones": {AccionCLAD.LISTAR, AccionCLAD.ACTUALIZAR},
        "pagos": {AccionCLAD.LISTAR, AccionCLAD.ACTUALIZAR},
        "crm": {AccionCLAD.LISTAR},
        "mi_negocio": {AccionCLAD.LISTAR},
    },
    RolUsuarioEnum.AUDITOR_SEGURIDAD: {
        "usuarios_internos": {AccionCLAD.LISTAR},
        "roles_permisos": {AccionCLAD.LISTAR},
        "bitacoras": {AccionCLAD.LISTAR},
        "reportes": {AccionCLAD.LISTAR},
        "metricas": {AccionCLAD.LISTAR},
    },
    RolUsuarioEnum.ANALISTA_NEGOCIO: {
        "metricas": {AccionCLAD.LISTAR},
        "reportes": {AccionCLAD.LISTAR},
    },
}


def has_permission(rol: RolUsuarioEnum, recurso: str, accion: AccionCLAD) -> bool:
    return accion in ROLE_PERMISSIONS.get(rol, {}).get(recurso, set())


def get_active_roles(user: "Usuario") -> frozenset[RolUsuarioEnum]:
    """Roles activos (`UsuarioRol.activo`) asignados al usuario."""
    return frozenset(r.rol for r in user.roles if r.activo)


def require_role(user: "Usuario", role: RolUsuarioEnum, message: str) -> None:
    """Lanza 403 si el usuario no tiene `role` entre sus roles activos."""
    if role not in get_active_roles(user):
        raise BussinesException(status_code=status.HTTP_403_FORBIDDEN, detail=message)
