"""
soporte_repository.py — Cola de trabajo de la mesa de ayuda.

Reúne en una sola consulta los casos que necesitan intervención humana. Hoy
son los reclamos de entrega y los reembolsos que quedaron registrados sin
ejecutar; cuando los pagos escalen por reintentos agotados o SLA vencido,
entran a esta misma lista.
"""

from sqlalchemy.orm import Session, joinedload

from tdservice.app.models.Entrega import Entrega
from tdservice.app.models.enums import EstadoEntregaEnum


def get_casos_abiertos(db: Session) -> list[Entrega]:
    """Entregas con un reclamo abierto o con una devolución pendiente.

    Ambas necesitan que alguien actúe: la primera para resolverla, la segunda
    para confirmar que el dinero volvió. Sin esta cola, las dos quedaban
    registradas y nadie las veía.
    """
    return (
        db.query(Entrega)
        .options(joinedload(Entrega.transaccion))
        .filter(
            (Entrega.estado_entrega == EstadoEntregaEnum.EN_DISPUTA)
            | (Entrega.requiere_reembolso.is_(True))
        )
        .order_by(Entrega.updated_at.desc())
        .all()
    )


def get_pagos_escalados(db: Session):
    """Pagos que se trabaron: reintentos agotados o comprobante sin revisar.

    Comparten cola con los reclamos de entrega porque para soporte son lo
    mismo: un pedido detenido que ninguna de las dos partes puede destrabar.
    """
    from tdservice.app.models.Transaccion import Transaccion

    return (
        db.query(Transaccion)
        .filter(Transaccion.requiere_soporte.is_(True))
        .order_by(Transaccion.updated_at.desc())
        .all()
    )
