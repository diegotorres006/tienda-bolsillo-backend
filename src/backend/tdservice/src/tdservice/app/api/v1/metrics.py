"""
Endpoints de metricas de negocio para soporte/analitica comercial.
Protegidos con permiso "metricas":LISTAR
(ANALISTA_NEGOCIO y AUDITOR_SEGURIDAD, ver core/permissions.py).
"""

from datetime import date

from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.permissions import AccionCLAD
from tdservice.app.core.security import require_permission
from tdservice.app.schemas.response.metrics import (
    MetricasNegocioResponse,
    PaginatedMetricasNegocioResponse,
)
from tdservice.app.services.interfaces.metrics_service import IMetricsService
from tdservice.app.services.metrics_service import get_metrics_service

router = APIRouter(prefix="/metrics", tags=["Métricas de Negocio"])


@router.get(
    "/negocios/{proveedor_id}",
    response_model=MetricasNegocioResponse,
    summary="Metricas de un negocio (proveedor) en un rango de fechas",
)
def get_metrics_for_business(
    proveedor_id: int,
    fecha_desde: date | None = Query(None),
    fecha_hasta: date | None = Query(None),
    db: Session = Depends(get_db),
    _: object = Depends(require_permission("metricas", AccionCLAD.LISTAR)),
    metrics_service: IMetricsService = Depends(get_metrics_service),
):
    """
    Devuelve las metricas agregadas de un negocio (proveedor) puntual.

    Args:
        proveedor_id (int): Id del negocio a consultar.
        fecha_desde (date, opcional): Filtra ofertas creadas desde esta fecha.
        fecha_hasta (date, opcional): Filtra ofertas creadas hasta esta fecha.
        db (Session): Sesion de base de datos (inyectada).
        _ (Usuario): Usuario autenticado con permiso metricas:LISTAR (inyectado).

    Returns:
        MetricasNegocioResponse: Metricas del negocio en el rango dado.
    """
    return metrics_service.get_metrics_for_business(
        db, proveedor_id, fecha_desde, fecha_hasta
    )


@router.get(
    "/negocios",
    response_model=PaginatedMetricasNegocioResponse,
    summary="Ranking de metricas de todos los negocios en un rango de fechas",
)
def get_metrics_ranking(
    page: int = Query(1, ge=1),
    limit: int = Query(20, ge=1, le=100),
    fecha_desde: date | None = Query(None),
    fecha_hasta: date | None = Query(None),
    db: Session = Depends(get_db),
    _: object = Depends(require_permission("metricas", AccionCLAD.LISTAR)),
    metrics_service: IMetricsService = Depends(get_metrics_service),
):
    """
    Devuelve el ranking paginado de metricas de todos los negocios.

    Args:
        page (int): Numero de pagina (1-indexed).
        limit (int): Cantidad de negocios por pagina (maximo 100).
        fecha_desde (date, opcional): Filtra ofertas creadas desde esta fecha.
        fecha_hasta (date, opcional): Filtra ofertas creadas hasta esta fecha.
        db (Session): Sesion de base de datos (inyectada).
        _ (Usuario): Usuario autenticado con permiso metricas:LISTAR (inyectado).

    Returns:
        PaginatedMetricasNegocioResponse: Pagina de negocios con sus metricas.
    """
    return metrics_service.get_metrics_ranking(db, page, limit, fecha_desde, fecha_hasta)
