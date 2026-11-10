"""
Todas las metricas de este modulo usan una sola ancla temporal:
Oferta.created_at. Es la unica fecha que existe siempre, incluso para ofertas
que nunca se convirtieron en venta -- necesario para la tasa de conversion.
"""

from datetime import date

from sqlalchemy import and_, case, func
from sqlalchemy.orm import Session

from tdservice.app.models.Categoria import Categoria
from tdservice.app.models.Entrega import Entrega
from tdservice.app.models.enums import EstadoEntregaEnum, MetodoEntregaEnum
from tdservice.app.models.Oferta import Oferta
from tdservice.app.models.Proveedor import Proveedor
from tdservice.app.models.Solicitud import Solicitud
from tdservice.app.models.Transaccion import Transaccion
from tdservice.app.utils.pagination import paginate

_TIEMPO_RESPUESTA_SEGUNDOS = func.extract("epoch", Oferta.created_at) - func.extract(
    "epoch", Solicitud.created_at
)

# NULL si la oferta no se convirtio en venta (sin match en el LEFT JOIN a Entrega).
_TIEMPO_CICLO_SEGUNDOS = func.extract("epoch", Entrega.fecha_entrega) - func.extract(
    "epoch", Solicitud.created_at
)

_TIEMPO_ENVIO_REAL_MINUTOS = (
    func.extract("epoch", Entrega.fecha_entrega - Entrega.fecha_despacho) / 60.0
)

_ENTREGA_DOMICILIO_EVALUABLE = and_(
    Entrega.id.isnot(None),
    Entrega.metodo_entrega != MetodoEntregaEnum.EN_LOCAL,
    Entrega.fecha_despacho.isnot(None),
    Entrega.fecha_entrega.isnot(None),
    Oferta.tiempo_envio_domicilio_minutos.isnot(None),
)

_ENTREGA_DOMICILIO_CUMPLIO_TIEMPO = and_(
    _ENTREGA_DOMICILIO_EVALUABLE,
    _TIEMPO_ENVIO_REAL_MINUTOS <= Oferta.tiempo_envio_domicilio_minutos,
)


def _select_metricas():
    """
    Construye la lista de columnas agregadas compartida por
    ``get_business_metrics`` y ``get_business_metrics_ranking``.

    Todas las columnas dependen de un LEFT JOIN previo Oferta -> Transaccion
    -> Entrega (con Entrega filtrada a estado_entrega = COMPLETADA en el ON),
    de forma que una oferta que nunca se convirtio en venta aporte NULL/0 en
    las columnas de venta, sin desaparecer de los conteos de oferta.

    Returns:
        list: Expresiones de SQLAlchemy listas para pasar a ``Session.query``.
    """
    return [
        func.count(Oferta.id).label("total_ofertas_creadas"),
        func.avg(_TIEMPO_RESPUESTA_SEGUNDOS).label("tiempo_respuesta_promedio_segundos"),
        func.count(Entrega.id).label("ventas_completadas"),
        func.avg(_TIEMPO_CICLO_SEGUNDOS).label("tiempo_ciclo_promedio_segundos"),
        func.coalesce(
            func.sum(case((Entrega.metodo_entrega == MetodoEntregaEnum.EN_LOCAL, 1), else_=0)),
            0,
        ).label("pedidos_retiro_local"),
        func.coalesce(
            func.sum(case((Entrega.metodo_entrega != MetodoEntregaEnum.EN_LOCAL, 1), else_=0)),
            0,
        ).label("pedidos_domicilio"),
        func.coalesce(
            func.sum(case((Entrega.id.isnot(None), Transaccion.monto_total), else_=0)),
            0,
        ).label("ingresos_totales"),
        func.coalesce(
            func.sum(case((_ENTREGA_DOMICILIO_EVALUABLE, 1), else_=0)), 0
        ).label("entregas_domicilio_evaluadas"),
        func.coalesce(
            func.sum(case((_ENTREGA_DOMICILIO_CUMPLIO_TIEMPO, 1), else_=0)), 0
        ).label("entregas_domicilio_cumplidas"),
    ]


def _fila_a_dict(row) -> dict:
    """
    Normaliza una fila cruda de SQLAlchemy (con columnas de ``_select_metricas``)
    a un dict con tipos Python nativos (int/float/None), sin calcular todavia
    los ratios derivados (eso lo hace la capa de servicio).

    Args:
        row: Fila devuelta por la query (``Row`` de SQLAlchemy).

    Returns:
        dict: Valores agregados en bruto para un proveedor.
    """
    return {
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
    }


def get_business_metrics(
    db: Session,
    proveedor_id: int,
    fecha_desde: date | None = None,
    fecha_hasta: date | None = None,
) -> dict:
    """
    Calcula las metricas agregadas de un solo negocio (proveedor), ancladas en
    la fecha de creacion de sus ofertas (``Oferta.created_at``).

    El proveedor debe existir; esta funcion no lo valida (responsabilidad de
    la capa de servicio). Al no usar GROUP BY, si no hay ofertas en el rango
    la agregacion igual devuelve una fila con count=0 / avg=NULL, en vez de
    lanzar una excepcion.

    Args:
        db (Session): Sesion de base de datos activa.
        proveedor_id (int): Id del negocio (proveedor) a consultar.
        fecha_desde (date, opcional): Filtra ofertas creadas desde esta fecha (inclusive).
        fecha_hasta (date, opcional): Filtra ofertas creadas hasta esta fecha (inclusive).

    Returns:
        dict: Valores agregados en bruto (ver ``_fila_a_dict``), sin los
        ratios derivados (tasa de conversion, ticket promedio, etc.).
    """
    condiciones = [Oferta.proveedor_id == proveedor_id]
    if fecha_desde:
        condiciones.append(Oferta.created_at >= fecha_desde)
    if fecha_hasta:
        condiciones.append(Oferta.created_at <= fecha_hasta)

    row = (
        db.query(*_select_metricas())
        .join(Solicitud, Solicitud.id == Oferta.solicitud_id)
        .outerjoin(Transaccion, Transaccion.orden_id == Oferta.id)
        .outerjoin(
            Entrega,
            and_(
                Entrega.transaccion_id == Transaccion.id,
                Entrega.estado_entrega == EstadoEntregaEnum.COMPLETADA,
            ),
        )
        .filter(*condiciones)
        .one()
    )
    return _fila_a_dict(row)


def get_business_metrics_ranking(
    db: Session,
    fecha_desde: date | None,
    fecha_hasta: date | None,
    page: int,
    limit: int,
) -> tuple[list, int]:
    """
    Calcula las mismas metricas que ``get_business_metrics`` pero para todos
    los negocios a la vez, paginadas.

    Parte desde ``Proveedor`` con LEFT JOIN hacia Oferta/Transaccion/Entrega
    para que un negocio sin ninguna oferta en el rango aparezca igual en el
    listado con valores en cero, en vez de desaparecer.

    Args:
        db (Session): Sesion de base de datos activa.
        fecha_desde (date, opcional): Filtra ofertas creadas desde esta fecha (inclusive).
        fecha_hasta (date, opcional): Filtra ofertas creadas hasta esta fecha (inclusive).
        page (int): Numero de pagina (1-indexed).
        limit (int): Cantidad de negocios por pagina.

    Returns:
        tuple[list, int]: Lista de filas (una por proveedor, con
        proveedor_id/nombre_comercial + las columnas de ``_select_metricas``)
        y el total de negocios (para calcular total_pages).
    """
    condiciones_oferta = [Oferta.proveedor_id == Proveedor.id]
    if fecha_desde:
        condiciones_oferta.append(Oferta.created_at >= fecha_desde)
    if fecha_hasta:
        condiciones_oferta.append(Oferta.created_at <= fecha_hasta)

    ventas_completadas = func.count(Entrega.id)

    query = (
        db.query(
            Proveedor.id.label("proveedor_id"),
            Proveedor.nombre_comercial.label("nombre_comercial"),
            *_select_metricas(),
        )
        .outerjoin(Oferta, and_(*condiciones_oferta))
        .outerjoin(Solicitud, Solicitud.id == Oferta.solicitud_id)
        .outerjoin(Transaccion, Transaccion.orden_id == Oferta.id)
        .outerjoin(
            Entrega,
            and_(
                Entrega.transaccion_id == Transaccion.id,
                Entrega.estado_entrega == EstadoEntregaEnum.COMPLETADA,
            ),
        )
        .group_by(Proveedor.id, Proveedor.nombre_comercial)
    )

    return paginate(query.order_by(ventas_completadas.desc()), page, limit)


def get_business_metrics_series(
    db: Session,
    proveedor_id: int,
    fecha_desde: date,
    fecha_hasta: date,
) -> tuple[str, list[dict]]:
    """
    Serie temporal de ventas/ingresos del negocio, agrupada por dia si el
    rango es de 31 dias o menos, o por semana si es mas largo -- evita
    devolver 90+ puntos diarios que no se leen en un grafico chico.

    Un dia/semana sin ninguna oferta creada no aparece en el resultado (no
    hay fila que agrupar); el llamador debe rellenar los huecos si necesita
    un eje continuo.

    Args:
        db (Session): Sesion de base de datos activa.
        proveedor_id (int): Id del negocio a consultar.
        fecha_desde (date): Filtra ofertas creadas desde esta fecha (inclusive).
        fecha_hasta (date): Filtra ofertas creadas hasta esta fecha (inclusive).

    Returns:
        tuple[str, list[dict]]: Granularidad usada ("day"/"week") y la lista
        de puntos {fecha, ventas_completadas, ingresos_totales}, ordenada
        cronologicamente.
    """
    dias_rango = (fecha_hasta - fecha_desde).days + 1
    granularidad = "day" if dias_rango <= 31 else "week"
    bucket = func.date_trunc(granularidad, Oferta.created_at)

    filas = (
        db.query(
            bucket.label("bucket"),
            func.count(Entrega.id).label("ventas_completadas"),
            func.coalesce(
                func.sum(case((Entrega.id.isnot(None), Transaccion.monto_total), else_=0)),
                0,
            ).label("ingresos_totales"),
        )
        .join(Solicitud, Solicitud.id == Oferta.solicitud_id)
        .outerjoin(Transaccion, Transaccion.orden_id == Oferta.id)
        .outerjoin(
            Entrega,
            and_(
                Entrega.transaccion_id == Transaccion.id,
                Entrega.estado_entrega == EstadoEntregaEnum.COMPLETADA,
            ),
        )
        .filter(
            Oferta.proveedor_id == proveedor_id,
            Oferta.created_at >= fecha_desde,
            Oferta.created_at <= fecha_hasta,
        )
        .group_by(bucket)
        .order_by(bucket)
        .all()
    )

    puntos = [
        {
            "fecha": fila.bucket.date(),
            "ventas_completadas": int(fila.ventas_completadas or 0),
            "ingresos_totales": float(fila.ingresos_totales or 0),
        }
        for fila in filas
    ]
    return granularidad, puntos


def get_business_metrics_por_categoria(
    db: Session,
    proveedor_id: int,
    fecha_desde: date | None,
    fecha_hasta: date | None,
) -> list[dict]:
    """
    Desglose de ventas/ingresos por categoria de la solicitud, para el
    grafico de pastel. Solo cuenta ofertas que terminaron en una entrega
    COMPLETADA -- una oferta sin venta no aporta a un reparto de ingresos.

    Usa ``Solicitud.categoria_id`` (una categoria por solicitud), no la
    relacion muchos-a-muchos ``Solicitud.categorias``: agrupar por esa
    ultima inflaria los totales, ya que una solicitud con varias categorias
    contaria su misma venta una vez por cada una.

    Args:
        db (Session): Sesion de base de datos activa.
        proveedor_id (int): Id del negocio a consultar.
        fecha_desde (date, opcional): Filtra ofertas creadas desde esta fecha.
        fecha_hasta (date, opcional): Filtra ofertas creadas hasta esta fecha.

    Returns:
        list[dict]: Filas {categoria, ventas_completadas, ingresos_totales}
        ordenadas de mayor a menor ingreso.
    """
    condiciones = [Oferta.proveedor_id == proveedor_id, Entrega.id.isnot(None)]
    if fecha_desde:
        condiciones.append(Oferta.created_at >= fecha_desde)
    if fecha_hasta:
        condiciones.append(Oferta.created_at <= fecha_hasta)

    nombre_categoria = func.coalesce(
        Categoria.nombre, Solicitud.categoria_otro, "Sin categoría"
    )
    ingresos = func.sum(Transaccion.monto_total)

    filas = (
        db.query(
            nombre_categoria.label("categoria"),
            func.count(Entrega.id).label("ventas_completadas"),
            ingresos.label("ingresos_totales"),
        )
        .select_from(Oferta)
        .join(Solicitud, Solicitud.id == Oferta.solicitud_id)
        .outerjoin(Categoria, Categoria.id == Solicitud.categoria_id)
        .join(Transaccion, Transaccion.orden_id == Oferta.id)
        .join(
            Entrega,
            and_(
                Entrega.transaccion_id == Transaccion.id,
                Entrega.estado_entrega == EstadoEntregaEnum.COMPLETADA,
            ),
        )
        .filter(*condiciones)
        .group_by(nombre_categoria)
        .order_by(ingresos.desc())
        .all()
    )

    return [
        {
            "categoria": fila.categoria,
            "ventas_completadas": int(fila.ventas_completadas or 0),
            "ingresos_totales": float(fila.ingresos_totales or 0),
        }
        for fila in filas
    ]


def get_business_metrics_por_dia_semana(
    db: Session,
    proveedor_id: int,
    fecha_desde: date,
    fecha_hasta: date,
) -> list[dict]:
    """
    Ventas/ingresos agrupados por dia de la semana (1=lunes ... 7=domingo,
    ISO 8601), para detectar patrones como "vendo mas los sabados".

    A diferencia de ``get_business_metrics_series``, no importa la fecha
    calendario exacta -- todas las ofertas del rango caen en uno de solo 7
    buckets (uno por dia de la semana), no uno por dia/semana transcurrida.

    Args:
        db (Session): Sesion de base de datos activa.
        proveedor_id (int): Id del negocio a consultar.
        fecha_desde (date): Filtra ofertas creadas desde esta fecha (inclusive).
        fecha_hasta (date): Filtra ofertas creadas hasta esta fecha (inclusive).

    Returns:
        list[dict]: Siempre 7 filas (lunes a domingo, en ese orden), con
        {dia_semana, ventas_completadas, ingresos_totales}. Un dia sin
        ninguna oferta en el rango aparece en cero, no ausente.
    """
    dia_semana = func.extract("isodow", Oferta.created_at)

    filas = (
        db.query(
            dia_semana.label("dia_semana"),
            func.count(Entrega.id).label("ventas_completadas"),
            func.coalesce(
                func.sum(case((Entrega.id.isnot(None), Transaccion.monto_total), else_=0)),
                0,
            ).label("ingresos_totales"),
        )
        .join(Solicitud, Solicitud.id == Oferta.solicitud_id)
        .outerjoin(Transaccion, Transaccion.orden_id == Oferta.id)
        .outerjoin(
            Entrega,
            and_(
                Entrega.transaccion_id == Transaccion.id,
                Entrega.estado_entrega == EstadoEntregaEnum.COMPLETADA,
            ),
        )
        .filter(
            Oferta.proveedor_id == proveedor_id,
            Oferta.created_at >= fecha_desde,
            Oferta.created_at <= fecha_hasta,
        )
        .group_by(dia_semana)
        .all()
    )

    por_dia = {int(fila.dia_semana): fila for fila in filas}
    return [
        {
            "dia_semana": i,
            "ventas_completadas": int(por_dia[i].ventas_completadas or 0) if i in por_dia else 0,
            "ingresos_totales": float(por_dia[i].ingresos_totales or 0) if i in por_dia else 0.0,
        }
        for i in range(1, 8)
    ]
