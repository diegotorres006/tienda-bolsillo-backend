
from sqlalchemy import func
from sqlalchemy.orm import Session

from tdservice.app.models.Calificacion import Calificacion


def create_calificacion(
    db: Session, calificacion: Calificacion, commit: bool = True
) -> Calificacion:
    """Crea una nueva calificación entre usuarios."""

    db.add(calificacion)
    if commit:
        db.commit()
        db.refresh(calificacion)
    else:
        db.flush()
    return calificacion


def get_calificacion_by_id(
    db: Session, calificacion_id: int
) -> Calificacion | None:
    """Obtiene una calificación por su ID."""

    return db.query(Calificacion).filter(Calificacion.id == calificacion_id).first()


def get_calificacion_by_evaluador_and_transaccion(
    db: Session, evaluador_id: int, transaccion_id: int
) -> Calificacion | None:
    """Obtiene la calificación emitida por un usuario para una transacción."""

    return (
        db.query(Calificacion)
        .filter(
            Calificacion.evaluador_id == evaluador_id,
            Calificacion.transaccion_id == transaccion_id,
        )
        .first()
    )


def count_calificaciones_by_evaluador(db: Session, evaluador_id: int) -> int:
    """Cuenta cuántas calificaciones a la contraparte emitió un usuario en
    total (como cliente o como proveedor, sin distinguir) — usado para
    disparar el pedido de calificar la app cada N calificaciones."""

    return (
        db.query(func.count(Calificacion.id))
        .filter(Calificacion.evaluador_id == evaluador_id)
        .scalar()
        or 0
    )


def get_promedio_by_evaluado(db: Session, evaluado_id: int) -> tuple[float, int]:
    """Promedio y cantidad de calificaciones recibidas por un usuario.

    Returns:
        tuple[float, int]: (promedio, total). promedio es 0.0 si total es 0.
    """

    promedio, total = (
        db.query(
            func.avg(Calificacion.puntuacion),
            func.count(Calificacion.id),
        )
        .filter(
            Calificacion.evaluado_id == evaluado_id,
            Calificacion.revelada.is_(True),
        )
        .one()
    )
    return (float(promedio) if promedio is not None else 0.0, total or 0)


def get_promedios_by_evaluados(
    db: Session, evaluado_ids: list[int]
) -> dict[int, tuple[float, int]]:
    """Promedio y total de calificaciones recibidas, para varios usuarios a
    la vez (evita N+1 al armar listados, ej. ofertas con el rating de cada
    proveedor). Los usuarios sin calificaciones simplemente no aparecen en
    el dict devuelto.
    """
    if not evaluado_ids:
        return {}

    rows = (
        db.query(
            Calificacion.evaluado_id,
            func.avg(Calificacion.puntuacion),
            func.count(Calificacion.id),
        )
        .filter(
            Calificacion.evaluado_id.in_(evaluado_ids),
            Calificacion.revelada.is_(True),
        )
        .group_by(Calificacion.evaluado_id)
        .all()
    )
    return {evaluado_id: (float(promedio), total) for evaluado_id, promedio, total in rows}


def revelar_calificaciones_de_transaccion(db: Session, transaccion_id: int) -> int:
    """Revela ambas calificaciones de una transacción a la vez.

    Se llama cuando la segunda parte califica: recién ahí ninguna de las dos
    pudo influir en la otra.
    """
    from datetime import datetime as _datetime

    count = (
        db.query(Calificacion)
        .filter(
            Calificacion.transaccion_id == transaccion_id,
            Calificacion.revelada.is_(False),
        )
        .update(
            {"revelada": True, "fecha_revelacion": _datetime.now()},
            synchronize_session="fetch",
        )
    )
    return count


def revelar_calificaciones_vencidas(db: Session, dias: int) -> int:
    """Revela las que llevan demasiado esperando a una contraparte que nunca
    calificó. Sin esto, quien califica solo nunca vería su nota publicada."""
    from datetime import datetime as _datetime
    from datetime import timedelta

    limite = _datetime.now() - timedelta(days=dias)
    count = (
        db.query(Calificacion)
        .filter(
            Calificacion.revelada.is_(False),
            Calificacion.created_at <= limite,
        )
        .update(
            {"revelada": True, "fecha_revelacion": _datetime.now()},
            synchronize_session="fetch",
        )
    )
    db.commit()
    return count


def get_cumplimiento_by_proveedores(
    db: Session, proveedor_ids: list[int]
) -> dict[int, tuple[float, int]]:
    """Tasa de cumplimiento por proveedor: de los pedidos que llegaron a un
    desenlace, cuántos terminaron bien.

    Cuenta como cumplido cada entrega COMPLETADA. Cuenta como fallido cada
    entrega CANCELADA, cada reclamo resuelto a favor del cliente y cada pedido
    que el proveedor no confirmó a tiempo — este último no queda registrado en
    la oferta (al expirar se limpia), por eso vive en un contador propio.

    Devuelve {proveedor_id: (tasa 0..1, pedidos_evaluados)}. Los proveedores
    sin desenlaces no aparecen: no se puede medir a quien no tiene historia.
    """
    from tdservice.app.models.Entrega import Entrega
    from tdservice.app.models.enums import EstadoEntregaEnum, ResolucionDisputaEnum
    from tdservice.app.models.Proveedor import Proveedor
    from tdservice.app.models.Transaccion import Transaccion

    if not proveedor_ids:
        return {}

    filas = (
        db.query(
            Transaccion.proveedor_id,
            func.count(Entrega.id).filter(
                Entrega.estado_entrega == EstadoEntregaEnum.COMPLETADA,
                (Entrega.disputa_a_favor.is_(None))
                | (Entrega.disputa_a_favor != ResolucionDisputaEnum.CLIENTE),
            ),
            func.count(Entrega.id).filter(
                (Entrega.estado_entrega == EstadoEntregaEnum.CANCELADA)
                | (Entrega.disputa_a_favor == ResolucionDisputaEnum.CLIENTE)
            ),
        )
        .join(Entrega, Entrega.transaccion_id == Transaccion.id)
        .filter(Transaccion.proveedor_id.in_(proveedor_ids))
        .group_by(Transaccion.proveedor_id)
        .all()
    )
    por_proveedor = {pid: (int(ok or 0), int(mal or 0)) for pid, ok, mal in filas}

    no_confirmados = dict(
        db.query(Proveedor.id, Proveedor.pedidos_no_confirmados)
        .filter(Proveedor.id.in_(proveedor_ids))
        .all()
    )

    resultado: dict[int, tuple[float, int]] = {}
    for proveedor_id in proveedor_ids:
        cumplidos, fallidos = por_proveedor.get(proveedor_id, (0, 0))
        fallidos += int(no_confirmados.get(proveedor_id) or 0)
        total = cumplidos + fallidos
        if total == 0:
            continue
        resultado[proveedor_id] = (cumplidos / total, total)

    return resultado


def get_cumplimiento_detalle_by_proveedor(db: Session, proveedor_id: int) -> dict:
    """Desglose del cumplimiento de un proveedor, para que pueda ver no solo
    su número sino qué se lo está bajando.

    Sin el desglose el porcentaje es una nota que no dice qué corregir.
    """
    from tdservice.app.models.Entrega import Entrega
    from tdservice.app.models.enums import EstadoEntregaEnum, ResolucionDisputaEnum
    from tdservice.app.models.Proveedor import Proveedor
    from tdservice.app.models.Transaccion import Transaccion

    fila = (
        db.query(
            func.count(Entrega.id).filter(
                Entrega.estado_entrega == EstadoEntregaEnum.COMPLETADA,
                (Entrega.disputa_a_favor.is_(None))
                | (Entrega.disputa_a_favor != ResolucionDisputaEnum.CLIENTE),
            ),
            func.count(Entrega.id).filter(
                Entrega.estado_entrega == EstadoEntregaEnum.CANCELADA
            ),
            func.count(Entrega.id).filter(
                Entrega.disputa_a_favor == ResolucionDisputaEnum.CLIENTE
            ),
        )
        .select_from(Transaccion)
        .join(Entrega, Entrega.transaccion_id == Transaccion.id)
        .filter(Transaccion.proveedor_id == proveedor_id)
        .one()
    )
    cumplidos, canceladas, disputas_perdidas = (int(v or 0) for v in fila)

    no_confirmados = int(
        db.query(Proveedor.pedidos_no_confirmados)
        .filter(Proveedor.id == proveedor_id)
        .scalar()
        or 0
    )

    fallidos = canceladas + disputas_perdidas + no_confirmados
    total = cumplidos + fallidos

    return {
        "cumplidos": cumplidos,
        "no_confirmados": no_confirmados,
        "entregas_canceladas": canceladas,
        "disputas_perdidas": disputas_perdidas,
        "total_evaluados": total,
        "porcentaje": round(cumplidos / total * 100) if total else None,
    }
