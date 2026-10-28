import math
from datetime import date, timedelta

from sqlalchemy.orm import Session

from tdservice.app.core.exceptions import ResourceNotFoundError
from tdservice.app.models.Proveedor import Proveedor
from tdservice.app.repository import metrics_repository
from tdservice.app.schemas.response.metrics import (
    MetricaCategoriaResponse,
    MetricaDiaSemanaResponse,
    MetricaSeriePuntoResponse,
    MetricasNegocioResponse,
    MetricasPorCategoriaResponse,
    MetricasPorDiaSemanaResponse,
    MetricasSerieResponse,
    PaginatedMetricasNegocioResponse,
)
from tdservice.app.services.interfaces.metrics_service import IMetricsService


def _fecha_inicio_semana(dia: date) -> date:
    """Lunes de la semana ISO que contiene ``dia`` -- mismo criterio que
    ``date_trunc('week', ...)`` en Postgres, usado en el repositorio."""
    return dia - timedelta(days=dia.weekday())


def _rellenar_huecos_serie(
    granularidad: str, fecha_desde: date, fecha_hasta: date, puntos: list[dict]
) -> list[dict]:
    """
    Completa la serie con un punto en cero para cada dia/semana del rango
    que no tuvo ninguna oferta -- el repositorio solo devuelve filas para
    los buckets con al menos una oferta, y un grafico de linea/barras con
    huecos en el eje X se lee mal.
    """
    por_fecha = {p["fecha"]: p for p in puntos}
    paso = timedelta(days=1) if granularidad == "day" else timedelta(days=7)
    cursor = fecha_desde if granularidad == "day" else _fecha_inicio_semana(fecha_desde)

    resultado = []
    while cursor <= fecha_hasta:
        resultado.append(
            por_fecha.get(cursor)
            or {"fecha": cursor, "ventas_completadas": 0, "ingresos_totales": 0.0}
        )
        cursor += paso
    return resultado


def _ratio(numerador: int, denominador: int) -> float | None:
    """
    Calcula un ratio numerador/denominador de forma segura.

    Args:
        numerador (int): Cantidad de casos favorables (p. ej. ventas completadas).
        denominador (int): Cantidad total de casos evaluados (p. ej. ofertas creadas).

    Returns:
        float | None: El ratio (0.0-1.0), o ``None`` si el denominador es 0
        (evita division por cero y deja explicito que no hay datos suficientes,
        en vez de devolver un 0 enganoso).
    """
    return (numerador / denominador) if denominador > 0 else None


def _fila_a_respuesta(proveedor_id: int, nombre_comercial: str | None, datos: dict) -> MetricasNegocioResponse:
    """
    Convierte el dict de agregados en bruto (de ``metrics_repository``) en el
    schema de respuesta publico, calculando los ratios derivados
    (tasa de conversion, ticket promedio, tasa de cumplimiento de envio).

    Args:
        proveedor_id (int): Id del negocio.
        nombre_comercial (str, opcional): Nombre comercial del negocio.
        datos (dict): Agregados en bruto devueltos por el repositorio
            (ver ``metrics_repository._fila_a_dict``).

    Returns:
        MetricasNegocioResponse: Respuesta completa lista para serializar.
    """
    return MetricasNegocioResponse(
        proveedor_id=proveedor_id,
        nombre_comercial=nombre_comercial,
        total_ofertas_creadas=datos["total_ofertas_creadas"],
        tiempo_respuesta_promedio_segundos=datos["tiempo_respuesta_promedio_segundos"],
        ventas_completadas=datos["ventas_completadas"],
        tasa_conversion_ofertas=_ratio(datos["ventas_completadas"], datos["total_ofertas_creadas"]),
        tiempo_ciclo_promedio_segundos=datos["tiempo_ciclo_promedio_segundos"],
        pedidos_retiro_local=datos["pedidos_retiro_local"],
        pedidos_domicilio=datos["pedidos_domicilio"],
        ingresos_totales=datos["ingresos_totales"],
        ticket_promedio=_ratio(datos["ingresos_totales"], datos["ventas_completadas"]),
        entregas_domicilio_evaluadas=datos["entregas_domicilio_evaluadas"],
        tasa_cumplimiento_tiempos_envio=_ratio(
            datos["entregas_domicilio_cumplidas"], datos["entregas_domicilio_evaluadas"]
        ),
    )


class MetricsService(IMetricsService):
    """
    Orquesta el calculo de metricas de negocio para soporte/analitica comercial.

    Todas las metricas usan una sola ancla temporal (``Oferta.created_at``, ver
    ``metrics_repository``) para que un mismo rango de fechas ("enero 2026")
    signifique lo mismo en cada campo de la respuesta.
    """

    def get_metrics_for_business(
        self,
        db: Session,
        proveedor_id: int,
        fecha_desde: date | None = None,
        fecha_hasta: date | None = None,
    ) -> MetricasNegocioResponse:
        """
        Obtiene las metricas agregadas de un negocio (proveedor) puntual.

        Args:
            db (Session): Sesion de base de datos activa.
            proveedor_id (int): Id del negocio a consultar.
            fecha_desde (date, opcional): Filtra ofertas creadas desde esta fecha.
            fecha_hasta (date, opcional): Filtra ofertas creadas hasta esta fecha.

        Returns:
            MetricasNegocioResponse: Metricas del negocio en el rango dado.

        Raises:
            ResourceNotFoundError: Si no existe un proveedor con ese id.
        """
        proveedor = db.query(Proveedor).filter(Proveedor.id == proveedor_id).first()
        if not proveedor:
            raise ResourceNotFoundError(
                f"No existe un negocio (proveedor) con id={proveedor_id}"
            )

        datos = metrics_repository.get_business_metrics(
            db, proveedor_id, fecha_desde, fecha_hasta
        )
        return _fila_a_respuesta(proveedor_id, proveedor.nombre_comercial, datos)

    def get_metrics_ranking(
        self,
        db: Session,
        page: int,
        limit: int,
        fecha_desde: date | None = None,
        fecha_hasta: date | None = None,
    ) -> PaginatedMetricasNegocioResponse:
        """
        Obtiene el ranking paginado de metricas de todos los negocios.

        Args:
            db (Session): Sesion de base de datos activa.
            page (int): Numero de pagina (1-indexed).
            limit (int): Cantidad de negocios por pagina.
            fecha_desde (date, opcional): Filtra ofertas creadas desde esta fecha.
            fecha_hasta (date, opcional): Filtra ofertas creadas hasta esta fecha.

        Returns:
            PaginatedMetricasNegocioResponse: Pagina de negocios con sus metricas,
            incluyendo negocios sin ninguna oferta en el rango (con valores en cero).
        """
        items, total = metrics_repository.get_business_metrics_ranking(
            db, fecha_desde, fecha_hasta, page, limit
        )
        total_pages = math.ceil(total / limit) if total else 0

        resultado = [
            _fila_a_respuesta(
                row.proveedor_id,
                row.nombre_comercial,
                {
                    "total_ofertas_creadas": int(row.total_ofertas_creadas or 0),
                    "tiempo_respuesta_promedio_segundos": (
                        float(row.tiempo_respuesta_promedio_segundos)
                        if row.tiempo_respuesta_promedio_segundos is not None
                        else None
                    ),
                    "ventas_completadas": int(row.ventas_completadas or 0),
                    "tiempo_ciclo_promedio_segundos": (
                        float(row.tiempo_ciclo_promedio_segundos)
                        if row.tiempo_ciclo_promedio_segundos is not None
                        else None
                    ),
                    "pedidos_retiro_local": int(row.pedidos_retiro_local or 0),
                    "pedidos_domicilio": int(row.pedidos_domicilio or 0),
                    "ingresos_totales": float(row.ingresos_totales or 0),
                    "entregas_domicilio_evaluadas": int(row.entregas_domicilio_evaluadas or 0),
                    "entregas_domicilio_cumplidas": int(row.entregas_domicilio_cumplidas or 0),
                },
            )
            for row in items
        ]

        return PaginatedMetricasNegocioResponse(
            items=resultado,
            page=page,
            limit=limit,
            total=total,
            total_pages=total_pages,
        )

    def get_metrics_series_for_business(
        self,
        db: Session,
        proveedor_id: int,
        fecha_desde: date,
        fecha_hasta: date,
    ) -> MetricasSerieResponse:
        """
        Serie temporal de ventas/ingresos del negocio, para graficar
        evolucion en el tiempo (linea o barras).

        Args:
            db (Session): Sesion de base de datos activa.
            proveedor_id (int): Id del negocio a consultar.
            fecha_desde (date): Filtra ofertas creadas desde esta fecha.
            fecha_hasta (date): Filtra ofertas creadas hasta esta fecha.

        Returns:
            MetricasSerieResponse: Granularidad usada y los puntos de la
            serie, sin huecos (dias/semanas sin ofertas quedan en cero).
        """
        granularidad, puntos = metrics_repository.get_business_metrics_series(
            db, proveedor_id, fecha_desde, fecha_hasta
        )
        puntos_completos = _rellenar_huecos_serie(
            granularidad, fecha_desde, fecha_hasta, puntos
        )
        return MetricasSerieResponse(
            granularidad="dia" if granularidad == "day" else "semana",
            puntos=[MetricaSeriePuntoResponse(**p) for p in puntos_completos],
        )

    def get_metrics_por_categoria_for_business(
        self,
        db: Session,
        proveedor_id: int,
        fecha_desde: date | None,
        fecha_hasta: date | None,
    ) -> MetricasPorCategoriaResponse:
        """
        Desglose de ventas/ingresos por categoria de la solicitud, para el
        grafico de pastel.

        Args:
            db (Session): Sesion de base de datos activa.
            proveedor_id (int): Id del negocio a consultar.
            fecha_desde (date, opcional): Filtra ofertas creadas desde esta fecha.
            fecha_hasta (date, opcional): Filtra ofertas creadas hasta esta fecha.

        Returns:
            MetricasPorCategoriaResponse: Categorias con al menos una venta
            en el rango, ordenadas de mayor a menor ingreso.
        """
        filas = metrics_repository.get_business_metrics_por_categoria(
            db, proveedor_id, fecha_desde, fecha_hasta
        )
        return MetricasPorCategoriaResponse(
            categorias=[MetricaCategoriaResponse(**f) for f in filas]
        )

    def get_metrics_por_dia_semana_for_business(
        self,
        db: Session,
        proveedor_id: int,
        fecha_desde: date,
        fecha_hasta: date,
    ) -> MetricasPorDiaSemanaResponse:
        """
        Patron de ventas/ingresos por dia de la semana del negocio, para
        detectar patrones como "vendo mas los sabados".

        Args:
            db (Session): Sesion de base de datos activa.
            proveedor_id (int): Id del negocio a consultar.
            fecha_desde (date): Filtra ofertas creadas desde esta fecha.
            fecha_hasta (date): Filtra ofertas creadas hasta esta fecha.

        Returns:
            MetricasPorDiaSemanaResponse: Los 7 dias de la semana (lunes a
            domingo), con ceros en los dias sin ventas en el rango.
        """
        filas = metrics_repository.get_business_metrics_por_dia_semana(
            db, proveedor_id, fecha_desde, fecha_hasta
        )
        return MetricasPorDiaSemanaResponse(
            dias=[MetricaDiaSemanaResponse(**f) for f in filas]
        )


def get_metrics_service() -> IMetricsService:
    return MetricsService()
