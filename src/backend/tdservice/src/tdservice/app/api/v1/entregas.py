from typing import Literal

from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.security import get_current_user
from tdservice.app.models.enums import EstadoEntregaEnum, EstadoTransaccionEnum
from tdservice.app.models.Usuario import Usuario
from tdservice.app.schemas.response.entrega_list import PaginatedEntregaListResponse
from tdservice.app.services.entrega_service import get_entrega_service
from tdservice.app.services.interfaces.entrega_service import IEntregaService

router = APIRouter(prefix="/entregas", tags=["Entregas"])


@router.get(
    "/mias",
    response_model=PaginatedEntregaListResponse,
    summary="Listar mis entregas optimizadas",
    description=(
        "Retorna la lista de entregas del actor actual lista para pintar cards "
        "en mobile, sin llamadas adicionales por item."
    ),
)
def get_mis_entregas(
    actor: Literal["cliente", "proveedor"] = Query(...),
    page: int = Query(1, ge=1),
    limit: int = Query(20, ge=1, le=100),
    estado_entrega: EstadoEntregaEnum | None = Query(None),
    estado_transaccion: EstadoTransaccionEnum | None = Query(None),
    solo_activas: bool = Query(False),
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    entrega_service: IEntregaService = Depends(get_entrega_service),
):
    return entrega_service.get_mis_entregas(
        db=db,
        current_user=current_user,
        actor=actor,
        page=page,
        limit=limit,
        estado_entrega=estado_entrega,
        estado_transaccion=estado_transaccion,
        solo_activas=solo_activas,
    )
