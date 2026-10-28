"""
soporte_cuentas.py — Ajustes de cuenta de cliente/proveedor gestionados por
soporte (rol SOPORTE_VENTAS, permisos "cliente_final"/"mi_negocio" del CLAD).

Hoy solo el tope de dispositivos concurrentes (ver migración 107): el
modelo de negocio es cobrarle a una cuenta para subirle cuántos
dispositivos puede tener abiertos con la misma sesión a la vez. Separado
de `soporte.py` (mesa de ayuda de pagos/entregas) porque es otro recurso
del CLAD, no un caso de la cola.
"""

from fastapi import APIRouter, Depends, status
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.exceptions import BussinesException
from tdservice.app.core.permissions import AccionCLAD, get_active_roles
from tdservice.app.core.security import require_permission
from tdservice.app.models.enums import RolUsuarioEnum
from tdservice.app.models.Usuario import Usuario

router = APIRouter(prefix="/soporte/cuentas", tags=["Soporte - Cuentas"])


class MaxDispositivosUpdateRequest(BaseModel):
    max_dispositivos_concurrentes: int = Field(
        gt=0,
        le=20,
        description="Tope de sesiones simultáneas para esta cuenta.",
    )


class MaxDispositivosResponse(BaseModel):
    usuario_id: int
    max_dispositivos_concurrentes: int


def _actualizar_max_dispositivos(
    db: Session,
    usuario_id: int,
    nuevo_valor: int,
    rol_esperado: RolUsuarioEnum,
) -> Usuario:
    usuario = db.get(Usuario, usuario_id)
    if usuario is None:
        raise BussinesException(
            detail="Usuario no encontrado",
            status_code=status.HTTP_404_NOT_FOUND,
        )
    if rol_esperado not in get_active_roles(usuario):
        raise BussinesException(
            detail=f"El usuario no tiene el rol {rol_esperado.value}",
            status_code=status.HTTP_400_BAD_REQUEST,
        )
    usuario.max_dispositivos_concurrentes = nuevo_valor
    db.commit()
    db.refresh(usuario)
    return usuario


@router.patch(
    "/clientes/{usuario_id}/max-dispositivos",
    response_model=MaxDispositivosResponse,
    summary="Cambiar el tope de dispositivos concurrentes de una cuenta de cliente",
)
def actualizar_max_dispositivos_cliente(
    usuario_id: int,
    data: MaxDispositivosUpdateRequest,
    db: Session = Depends(get_db),
    _: Usuario = Depends(require_permission("cliente_final", AccionCLAD.ACTUALIZAR)),
) -> MaxDispositivosResponse:
    usuario = _actualizar_max_dispositivos(
        db,
        usuario_id,
        data.max_dispositivos_concurrentes,
        RolUsuarioEnum.CLIENTE_FINAL,
    )
    return MaxDispositivosResponse(
        usuario_id=usuario.id,
        max_dispositivos_concurrentes=usuario.max_dispositivos_concurrentes,
    )


@router.patch(
    "/proveedores/{usuario_id}/max-dispositivos",
    response_model=MaxDispositivosResponse,
    summary="Cambiar el tope de dispositivos concurrentes de una cuenta de proveedor",
)
def actualizar_max_dispositivos_proveedor(
    usuario_id: int,
    data: MaxDispositivosUpdateRequest,
    db: Session = Depends(get_db),
    _: Usuario = Depends(require_permission("mi_negocio", AccionCLAD.ACTUALIZAR)),
) -> MaxDispositivosResponse:
    usuario = _actualizar_max_dispositivos(
        db,
        usuario_id,
        data.max_dispositivos_concurrentes,
        RolUsuarioEnum.PROVEEDOR,
    )
    return MaxDispositivosResponse(
        usuario_id=usuario.id,
        max_dispositivos_concurrentes=usuario.max_dispositivos_concurrentes,
    )
