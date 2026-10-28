import logging
from datetime import date

from sqlalchemy import and_, or_
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session, selectinload

from tdservice.app.models.Cuenta import Cuenta
from tdservice.app.models.Entrega import Entrega
from tdservice.app.models.enums import (
    ESTADOS_ENTREGA_TERMINALES,
    EstadoTransaccionEnum,
)
from tdservice.app.models.ImagenTransferencia import ImagenTransferencia
from tdservice.app.models.Transaccion import Transaccion
from tdservice.app.models.Transferencia import Transferencia
from tdservice.app.utils.pagination import paginate

logger = logging.getLogger(__name__)


def _eager_query(db: Session):
    """Query base con relaciones cargadas eagerly."""
    return (
        db.query(Transaccion)
        .options(
            selectinload(Transaccion.imagen),
            selectinload(Transaccion.transferencias).options(
                selectinload(Transferencia.cuenta_origen).selectinload(Cuenta.banco),
                selectinload(Transferencia.cuenta_destino).selectinload(Cuenta.banco),
            ),
            selectinload(Transaccion.entrega),
        )
    )


def get_transaccion_en_curso_entre(
    db: Session, cliente_id: int, proveedor_id: int
) -> Transaccion | None:
    """La transacción sin resolver entre este cliente y este proveedor, si la
    hay: pago PENDIENTE, o pago VERIFICADO cuya entrega todavía no llegó a un
    estado terminal. Misma noción de "en curso" que impide dar de baja la
    cuenta (`account_deletion_service`)."""
    return (
        db.query(Transaccion)
        .outerjoin(Entrega, Entrega.transaccion_id == Transaccion.id)
        .filter(
            Transaccion.cliente_id == cliente_id,
            Transaccion.proveedor_id == proveedor_id,
            or_(
                Transaccion.estado == EstadoTransaccionEnum.PENDIENTE,
                and_(
                    Transaccion.estado == EstadoTransaccionEnum.VERIFICADO,
                    Entrega.estado_entrega.notin_(ESTADOS_ENTREGA_TERMINALES),
                ),
            ),
        )
        .order_by(Transaccion.created_at.desc())
        .first()
    )


def _persist(db: Session, entity):
    try:
        db.commit()
        db.refresh(entity)
        return entity
    except SQLAlchemyError:
        db.rollback()
        logger.exception("Transaccion fallida en la base de datos.")
        raise


def register(db: Session, transaccion: Transaccion, commit: bool = True) -> Transaccion:
    db.add(transaccion)
    if commit:
        return _persist(db, transaccion)
    db.flush()
    return transaccion


def get_by_id(db: Session, transaccion_id: int) -> Transaccion | None:
    return _eager_query(db).filter(Transaccion.id == transaccion_id).first()


def get_by_id_for_update(db: Session, transaccion_id: int) -> Transaccion | None:
    """Igual que `get_by_id`, pero bloquea la fila (SELECT FOR UPDATE) para
    que dos validaciones/anulaciones concurrentes de la misma transacción
    (dos operarios del mismo negocio, dos dispositivos) no pasen ambas el
    chequeo de estado antes de que cualquiera confirme."""
    return (
        _eager_query(db)
        .filter(Transaccion.id == transaccion_id)
        .with_for_update()
        .first()
    )


def get_all(db: Session) -> list[Transaccion]:
    return _eager_query(db).all()


def get_by_cliente_id(db: Session, cliente_id: int) -> list[Transaccion]:
    return _eager_query(db).filter(Transaccion.cliente_id == cliente_id).all()


def update(db: Session, transaccion: Transaccion, commit: bool = True) -> Transaccion:
    if commit:
        return _persist(db, transaccion)
    db.flush()
    return transaccion


def anular(db: Session, transaccion: Transaccion, commit: bool = True) -> Transaccion:
    transaccion.estado = EstadoTransaccionEnum.CANCELADO
    if commit:
        return _persist(db, transaccion)
    db.flush()
    return transaccion


def verificar(db: Session, transaccion: Transaccion, commit: bool = True) -> Transaccion:
    transaccion.estado = EstadoTransaccionEnum.VERIFICADO
    if commit:
        return _persist(db, transaccion)
    db.flush()
    return transaccion


def get_by_orden_id(db: Session, orden_id: int) -> Transaccion | None:
    return _eager_query(db).filter(Transaccion.orden_id == orden_id).first()


def save_imagen(
    db: Session, imagen: ImagenTransferencia, commit: bool = True
) -> ImagenTransferencia:
    db.add(imagen)
    if commit:
        return _persist(db, imagen)
    db.flush()
    return imagen


def get_imagen_by_transaccion_id(
    db: Session, transaccion_id: int
) -> ImagenTransferencia | None:
    return (
        db.query(ImagenTransferencia)
        .filter(ImagenTransferencia.transaccion_id == transaccion_id)
        .first()
    )


def update_imagen(db: Session, imagen: ImagenTransferencia) -> ImagenTransferencia:
    return _persist(db, imagen)


def get_paginated_by_cliente_id(
    db: Session,
    cliente_id: int,
    page: int,
    limit: int,
    estado: EstadoTransaccionEnum | None = None,
    fecha_desde: date | None = None,
    fecha_hasta: date | None = None,
    proveedor_id: int | None = None,
) -> tuple[list[Transaccion], int]:
    q = _eager_query(db).filter(Transaccion.cliente_id == cliente_id)
    if proveedor_id is not None:
        q = q.filter(Transaccion.proveedor_id == proveedor_id)
    if estado:
        q = q.filter(Transaccion.estado == estado)
    if fecha_desde:
        q = q.filter(Transaccion.fecha_pago >= fecha_desde)
    if fecha_hasta:
        q = q.filter(Transaccion.fecha_pago <= fecha_hasta)
    return paginate(q.order_by(Transaccion.id.desc()), page, limit)


def get_paginated_by_proveedor_id(
    db: Session,
    proveedor_id: int,
    page: int,
    limit: int,
    estado: EstadoTransaccionEnum | None = None,
    fecha_desde: date | None = None,
    fecha_hasta: date | None = None,
) -> tuple[list[Transaccion], int]:
    q = _eager_query(db).filter(Transaccion.proveedor_id == proveedor_id)
    if estado:
        q = q.filter(Transaccion.estado == estado)
    if fecha_desde:
        q = q.filter(Transaccion.fecha_pago >= fecha_desde)
    if fecha_hasta:
        q = q.filter(Transaccion.fecha_pago <= fecha_hasta)
    return paginate(q.order_by(Transaccion.id.desc()), page, limit)
