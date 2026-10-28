import logging

from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from tdservice.app.models.Transferencia import Transferencia

logger = logging.getLogger(__name__)


def _persist(db: Session, entity):
    try:
        db.commit()
        db.refresh(entity)
        return entity
    except SQLAlchemyError:
        db.rollback()
        logger.exception("Error al persistir Transferencia.")
        raise


def save(db: Session, transferencia: Transferencia, commit: bool = True) -> Transferencia:
    db.add(transferencia)
    if commit:
        return _persist(db, transferencia)
    db.flush()
    return transferencia


def get_by_id(db: Session, transferencia_id: int) -> Transferencia | None:
    return db.query(Transferencia).filter(Transferencia.id == transferencia_id).first()


def get_by_transaccion_id(db: Session, transaccion_id: int) -> list[Transferencia]:
    return (
        db.query(Transferencia)
        .filter(Transferencia.transaccion_id == transaccion_id)
        .all()
    )


def update(db: Session, transferencia: Transferencia) -> Transferencia:
    return _persist(db, transferencia)
