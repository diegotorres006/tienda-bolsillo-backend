"""
metricas_proveedor.py — El proveedor consulta las métricas de su propio negocio.

El cálculo ya existía en `metrics.py`, pero ese endpoint recibe el
`proveedor_id` por la URL y está reservado a los roles internos de analítica.
Dárselo al proveedor habría bastado para que leyera los ingresos de la
competencia cambiando un número. Aquí el negocio sale del token, no del path.
"""

from datetime import date, timedelta

from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.security import get_current_user, get_provider
from tdservice.app.models import Usuario
from tdservice.app.schemas.response.metrics import (
    MetricasNegocioResponse,
    MetricasPorCategoriaResponse,
    MetricasPorDiaSemanaResponse,
    MetricasSerieResponse,
)
from tdservice.app.services.interfaces.metrics_service import IMetricsService
from tdservice.app.services.metrics_service import get_metrics_service

router = APIRouter(prefix="/providers/me/metricas", tags=["provider-metricas"])

# Sin rango explícito, el negocio pregunta "cómo voy": un mes es suficiente
# para que un negocio con pocos pedidos al día tenga algo que mirar.
_DIAS_POR_DEFECTO = 30


@router.get(
    "",
    response_model=MetricasNegocioResponse,
    summary="Mis métricas como proveedor",
    description=(
        "Ventas, ingresos, conversión, tiempos de respuesta y cumplimiento de "
        "los plazos de envío del negocio autenticado, en un rango de fechas. "
        "Sin rango, los últimos 30 días."
    ),
)
def get_mis_metricas(
    fecha_desde: date | None = Query(None),
    fecha_hasta: date | None = Query(None),
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    metrics_service: IMetricsService = Depends(get_metrics_service),
) -> MetricasNegocioResponse:
    proveedor = get_provider(db, current_user)

    if fecha_hasta is None:
        fecha_hasta = date.today()
    if fecha_desde is None:
        fecha_desde = fecha_hasta - timedelta(days=_DIAS_POR_DEFECTO)

    return metrics_service.get_metrics_for_business(
        db, proveedor.id, fecha_desde, fecha_hasta
    )


@router.get(
    "/serie",
    response_model=MetricasSerieResponse,
    summary="Mi serie temporal de ventas/ingresos",
    description=(
        "Ventas e ingresos agrupados por dia o por semana (segun el ancho del "
        "rango) para graficar la evolucion en el tiempo. Sin rango, los "
        "últimos 30 días."
    ),
)
def get_mi_serie_metricas(
    fecha_desde: date | None = Query(None),
    fecha_hasta: date | None = Query(None),
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    metrics_service: IMetricsService = Depends(get_metrics_service),
) -> MetricasSerieResponse:
    proveedor = get_provider(db, current_user)

    if fecha_hasta is None:
        fecha_hasta = date.today()
    if fecha_desde is None:
        fecha_desde = fecha_hasta - timedelta(days=_DIAS_POR_DEFECTO)

    return metrics_service.get_metrics_series_for_business(
        db, proveedor.id, fecha_desde, fecha_hasta
    )


@router.get(
    "/categorias",
    response_model=MetricasPorCategoriaResponse,
    summary="Mis ventas por categoría",
    description=(
        "Desglose de ventas e ingresos por categoría de la solicitud, para "
        "graficar reparto (pastel/dona). Solo incluye categorías con al "
        "menos una venta en el rango. Sin rango, los últimos 30 días."
    ),
)
def get_mis_metricas_por_categoria(
    fecha_desde: date | None = Query(None),
    fecha_hasta: date | None = Query(None),
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    metrics_service: IMetricsService = Depends(get_metrics_service),
) -> MetricasPorCategoriaResponse:
    proveedor = get_provider(db, current_user)

    if fecha_hasta is None:
        fecha_hasta = date.today()
    if fecha_desde is None:
        fecha_desde = fecha_hasta - timedelta(days=_DIAS_POR_DEFECTO)

    return metrics_service.get_metrics_por_categoria_for_business(
        db, proveedor.id, fecha_desde, fecha_hasta
    )


@router.get(
    "/dia-semana",
    response_model=MetricasPorDiaSemanaResponse,
    summary="Mis ventas por día de la semana",
    description=(
        "Ventas e ingresos agrupados por día de la semana (lunes a domingo), "
        "sumando todas las semanas del rango -- para detectar patrones como "
        "'vendo más los sábados'. Sin rango, los últimos 30 días."
    ),
)
def get_mis_metricas_por_dia_semana(
    fecha_desde: date | None = Query(None),
    fecha_hasta: date | None = Query(None),
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    metrics_service: IMetricsService = Depends(get_metrics_service),
) -> MetricasPorDiaSemanaResponse:
    proveedor = get_provider(db, current_user)

    if fecha_hasta is None:
        fecha_hasta = date.today()
    if fecha_desde is None:
        fecha_desde = fecha_hasta - timedelta(days=_DIAS_POR_DEFECTO)

    return metrics_service.get_metrics_por_dia_semana_for_business(
        db, proveedor.id, fecha_desde, fecha_hasta
    )
