import logging

from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from tdservice.app.models.Cuenta import Cuenta
from tdservice.app.models.enums import EstadoCuentaEnum
from tdservice.app.models.Usuario import Usuario
from tdservice.app.utils.crypto import hash_for_lookup

logger = logging.getLogger(__name__)


def _persist(db: Session, entity):
    try:
        db.commit()
        db.refresh(entity)
        return entity
    except SQLAlchemyError:
        db.rollback()
        logger.exception("Error al persistir Cuenta.")
        raise


def save(db: Session, cuenta: Cuenta) -> Cuenta:
    db.add(cuenta)
    return _persist(db, cuenta)


def get_by_id(db: Session, cuenta_id: int) -> Cuenta | None:
    from sqlalchemy.orm import selectinload
    return db.query(Cuenta).options(selectinload(Cuenta.banco)).filter(Cuenta.id == cuenta_id).first()


def get_by_usuario_id(db: Session, usuario_id: int) -> list[Cuenta]:
    from sqlalchemy.orm import selectinload
    return (
        db.query(Cuenta)
        .options(selectinload(Cuenta.banco))
        .filter(Cuenta.usuario_id == usuario_id, Cuenta.estado == EstadoCuentaEnum.ACTIVO)
        .order_by(Cuenta.id)
        .all()
    )


def get_by_usuario_id_todos_estados(db: Session, usuario_id: int) -> list[Cuenta]:
    """Igual que get_by_usuario_id pero sin filtrar por estado -- para la
    pantalla de "mis cuentas", donde el dueño necesita ver también las que
    están PENDIENTE_VERIFICACION o RECHAZADA, no solo las ya usables. No se
    usa en ningún flujo que seleccione una cuenta para cobrar/pagar/
    transferir (esos siguen filtrando ACTIVO vía get_by_usuario_id)."""
    from sqlalchemy.orm import selectinload
    return (
        db.query(Cuenta)
        .options(selectinload(Cuenta.banco))
        .filter(Cuenta.usuario_id == usuario_id, Cuenta.estado != EstadoCuentaEnum.INACTIVO)
        .order_by(Cuenta.id)
        .all()
    )


def get_by_proveedor_id(
    db: Session, proveedor_id: int, incluir_pendientes: bool = False
) -> list[Cuenta]:
    """Busca cuentas del usuario asociado a un proveedor."""
    from sqlalchemy.orm import selectinload

    from tdservice.app.models.Proveedor import Proveedor
    query = (
        db.query(Cuenta)
        .options(selectinload(Cuenta.banco))
        .join(Usuario, Cuenta.usuario_id == Usuario.id)
        .join(Proveedor, Proveedor.usuario_id == Usuario.id)
        .filter(Proveedor.id == proveedor_id)
    )
    if incluir_pendientes:
        query = query.filter(Cuenta.estado != EstadoCuentaEnum.INACTIVO)
    else:
        query = query.filter(Cuenta.estado == EstadoCuentaEnum.ACTIVO)
    return query.all()


def get_by_numero_cuenta(db: Session, numero_cuenta: str) -> Cuenta | None:
    return (
        db.query(Cuenta)
        .filter(Cuenta.numero_cuenta_hash == hash_for_lookup(numero_cuenta))
        .first()
    )


def update(db: Session, cuenta: Cuenta) -> Cuenta:
    return _persist(db, cuenta)


def deactivate(db: Session, cuenta: Cuenta) -> Cuenta:
    cuenta.estado = EstadoCuentaEnum.INACTIVO
    return _persist(db, cuenta)
