from datetime import date

from pydantic import BaseModel, Field


class MetricasNegocioResponse(BaseModel):
    """
    Metricas agregadas de un negocio (proveedor) para un rango de fechas dado.

    Todos los campos estan anclados a la misma fecha de referencia,
    ``Oferta.created_at`` (cuando el proveedor creo la oferta), para que
    ``fecha_desde``/``fecha_hasta`` signifiquen lo mismo en todos los campos.
    Esto incluye ofertas que nunca se convirtieron en venta, necesario para
    poder calcular tasas de conversion y tiempos de respuesta.
    """

    proveedor_id: int
    nombre_comercial: str | None = None

    total_ofertas_creadas: int = Field(
        description="Cantidad de ofertas creadas por el negocio en el rango, hayan "
        "o no terminado en venta"
    )
    tiempo_respuesta_promedio_segundos: float | None = Field(
        None,
        description="Promedio de Oferta.created_at - Solicitud.created_at, en "
        "segundos; cuanto tarda el negocio en responder a una solicitud",
    )

    ventas_completadas: int = Field(
        description="Cantidad de esas ofertas que terminaron en una entrega "
        "con estado COMPLETADA"
    )
    tasa_conversion_ofertas: float | None = Field(
        None,
        description="ventas_completadas / total_ofertas_creadas (0.0-1.0); "
        "None si no hubo ofertas en el rango",
    )
    tiempo_ciclo_promedio_segundos: float | None = Field(
        None,
        description="Promedio de Entrega.fecha_entrega - Solicitud.created_at, en "
        "segundos, solo para las ventas completadas",
    )

    pedidos_retiro_local: int = Field(description="Ventas completadas con retiro en local")
    pedidos_domicilio: int = Field(description="Ventas completadas con entrega a domicilio")

    ingresos_totales: float = Field(
        description="Suma de Transaccion.monto_total de las ventas completadas en el rango"
    )
    ticket_promedio: float | None = Field(
        None, description="ingresos_totales / ventas_completadas; None si no hay ventas"
    )

    entregas_domicilio_evaluadas: int = Field(
        description="Entregas a domicilio completadas con tiempo prometido y fechas "
        "reales registradas, sobre las que se puede evaluar cumplimiento de SLA"
    )
    tasa_cumplimiento_tiempos_envio: float | None = Field(
        None,
        description="Proporcion de esas entregas cuyo tiempo real "
        "(fecha_entrega - fecha_despacho) no supero el tiempo_envio_domicilio_minutos "
        "prometido en la oferta; None si no hay entregas evaluables",
    )


class PaginatedMetricasNegocioResponse(BaseModel):
    """Pagina de metricas de negocio, una fila por proveedor."""

    items: list[MetricasNegocioResponse]
    page: int
    limit: int
    total: int
    total_pages: int


class MetricaSeriePuntoResponse(BaseModel):
    """Un punto de la serie temporal de ventas/ingresos."""

    fecha: date
    ventas_completadas: int
    ingresos_totales: float


class MetricasSerieResponse(BaseModel):
    """
    Serie temporal de ventas/ingresos del negocio, agrupada por dia o por
    semana segun el ancho del rango pedido (evita devolver 90+ puntos
    diarios en un rango de trimestre, ilegibles en un grafico chico).
    """

    granularidad: str = Field(
        description="'dia' o 'semana', elegida automaticamente segun el ancho del rango"
    )
    puntos: list[MetricaSeriePuntoResponse]


class MetricaCategoriaResponse(BaseModel):
    """Ventas/ingresos de una categoria de solicitud, para el grafico de pastel."""

    categoria: str
    ventas_completadas: int
    ingresos_totales: float


class MetricasPorCategoriaResponse(BaseModel):
    """
    Desglose de ventas por categoria de la solicitud (Solicitud.categoria_id).
    Solo incluye ofertas que terminaron en venta -- una categoria sin ventas
    no aporta nada a un grafico de reparto de ingresos.
    """

    categorias: list[MetricaCategoriaResponse]


class MetricaDiaSemanaResponse(BaseModel):
    """Ventas/ingresos de un dia de la semana, para detectar patrones."""

    dia_semana: int = Field(description="1=lunes ... 7=domingo (ISO 8601)")
    ventas_completadas: int
    ingresos_totales: float


class MetricasPorDiaSemanaResponse(BaseModel):
    """
    Patron de ventas por dia de la semana (ej. "vendo mas los sabados"),
    sumando todas las semanas del rango pedido. Siempre trae los 7 dias,
    lunes a domingo -- un dia sin ventas en el rango viene en cero.
    """

    dias: list[MetricaDiaSemanaResponse]
