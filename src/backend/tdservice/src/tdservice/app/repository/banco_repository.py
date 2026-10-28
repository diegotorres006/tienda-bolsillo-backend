import logging

from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from tdservice.app.models.Banco import Banco
from tdservice.app.models.enums import EstadoBancoEnum

logger = logging.getLogger(__name__)


def _persist(db: Session, entity):
    try:
        db.commit()
        db.refresh(entity)
        return entity
    except SQLAlchemyError:
        db.rollback()
        logger.exception("Error al persistir Banco.")
        raise


def save(db: Session, banco: Banco) -> Banco:
    db.add(banco)
    return _persist(db, banco)


def get_by_id(db: Session, banco_id: int) -> Banco | None:
    return db.query(Banco).filter(Banco.id == banco_id).first()


def get_all(db: Session) -> list[Banco]:
    return db.query(Banco).filter(Banco.estado == EstadoBancoEnum.ACTIVO).all()


def update(db: Session, banco: Banco) -> Banco:
    return _persist(db, banco)
