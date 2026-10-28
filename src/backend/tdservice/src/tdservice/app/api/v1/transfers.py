from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.security import get_current_user
from tdservice.app.models import RolUsuarioEnum, Usuario
from tdservice.app.schemas.response.traspaso import TraspasoSchema
from tdservice.app.services.interfaces.traspaso_service import ITraspasoService
from tdservice.app.services.traspaso_service import get_traspaso_service

router = APIRouter(prefix="/transfers", tags=["transfers"])


def _require_proveedor(current_user: Usuario) -> None:
    user_roles = [role.rol for role in current_user.roles if role.activo]
    if RolUsuarioEnum.PROVEEDOR not in user_roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Acceso denegado: se requiere rol PROVEEDOR",
        )


@router.get(
    "/pending",
    response_model=list[TraspasoSchema],
    status_code=status.HTTP_200_OK,
    summary="Traslados pendientes de confirmar (Fase 4 / HU-2c)",
    description="""
    Traslados en estado PROPUESTO. Una cuenta delegada de sucursal solo ve
    los que le corresponden a su propio local; el dueño ve todos los de su
    red (vista consolidada).

    **Requiere autenticación JWT y rol PROVEEDOR.**
    """,
)
def get_pending_transfers(
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    traspaso_service: ITraspasoService = Depends(get_traspaso_service),
) -> list[TraspasoSchema]:
    _require_proveedor(current_user)
    return traspaso_service.listar_pendientes(db, current_user)


@router.post(
    "/{traspaso_id}/ack",
    response_model=TraspasoSchema,
    status_code=status.HTTP_200_OK,
    summary="Confirmar un traslado propuesto",
    description="""
    El local destino confirma que puede atender el pedido trasladado.
    Recién ahí pasa a su bandeja normal de pendientes.

    **Requiere autenticación JWT y rol PROVEEDOR.**
    """,
)
def ack_transfer(
    traspaso_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    traspaso_service: ITraspasoService = Depends(get_traspaso_service),
) -> TraspasoSchema:
    _require_proveedor(current_user)
    return traspaso_service.ack_traspaso(db, traspaso_id, current_user)


@router.post(
    "/{traspaso_id}/decline",
    response_model=TraspasoSchema,
    status_code=status.HTTP_200_OK,
    summary="Declinar un traslado propuesto",
    description="""
    El local destino indica que no puede atenderlo. El sistema escala de
    inmediato al siguiente local de la cadena, sin esperar el timeout.

    **Requiere autenticación JWT y rol PROVEEDOR.**
    """,
)
def decline_transfer(
    traspaso_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    traspaso_service: ITraspasoService = Depends(get_traspaso_service),
) -> TraspasoSchema:
    _require_proveedor(current_user)
    return traspaso_service.declinar_traspaso(db, traspaso_id, current_user)
