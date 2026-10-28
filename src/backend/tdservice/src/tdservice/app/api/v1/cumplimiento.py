"""
cumplimiento.py — El proveedor consulta su propio cumplimiento.

El cliente ya ve el porcentaje de cada negocio en las ofertas, y ese número
además decide el orden en que aparecen. Sin esta vista, el proveedor sería
rankeado por una métrica que no puede consultar ni entender.
"""

from fastapi import APIRouter, Depends
from pydantic import BaseModel
from sqlalchemy.orm import Session

from tdservice.app.core.config import DB_CONFIG
from tdservice.app.core.database import get_db
from tdservice.app.core.security import get_current_user, get_provider
from tdservice.app.models import Usuario
from tdservice.app.repository.calificacion_repository import (
    get_cumplimiento_detalle_by_proveedor,
)

router = APIRouter(prefix="/providers/me/cumplimiento", tags=["provider-cumplimiento"])


class CumplimientoResponse(BaseModel):
    """Cuánto cumple el negocio y qué se lo está bajando."""

    # Null mientras esté en período de gracia: un porcentaje sobre un par de
    # pedidos diría más del azar que del negocio.
    porcentaje: int | None = None
    total_evaluados: int = 0
    en_gracia: bool = True
    pedidos_para_salir_de_gracia: int = 0

    cumplidos: int = 0
    no_confirmados: int = 0
    entregas_canceladas: int = 0
    disputas_perdidas: int = 0


@router.get(
    "",
    response_model=CumplimientoResponse,
    summary="Mi cumplimiento como proveedor",
    description=(
        "Porcentaje de pedidos llevados a buen término y el desglose de lo que "
        "lo está bajando. Es la métrica que define el orden en que aparecen "
        "sus ofertas frente a las de otros negocios."
    ),
)
def get_mi_cumplimiento(
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> CumplimientoResponse:
    proveedor = get_provider(db, current_user)
    detalle = get_cumplimiento_detalle_by_proveedor(db, proveedor.id)

    gracia = DB_CONFIG.cumplimiento_pedidos_gracia
    total = detalle["total_evaluados"]
    en_gracia = total < gracia

    return CumplimientoResponse(
        porcentaje=None if en_gracia else detalle["porcentaje"],
        total_evaluados=total,
        en_gracia=en_gracia,
        pedidos_para_salir_de_gracia=max(0, gracia - total),
        cumplidos=detalle["cumplidos"],
        no_confirmados=detalle["no_confirmados"],
        entregas_canceladas=detalle["entregas_canceladas"],
        disputas_perdidas=detalle["disputas_perdidas"],
    )
