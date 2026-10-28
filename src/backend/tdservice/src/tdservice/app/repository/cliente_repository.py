
from sqlalchemy.orm import Session

from tdservice.app.models.Cliente import Cliente


def get_cliente_by_id(db: Session, cliente_id: int) -> Cliente | None:
    """
    Obtiene un cliente por su ID.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        cliente_id (int): ID del cliente a buscar

    Returns:
        Cliente | None: Instancia del cliente si existe, None si no
    """
    return db.query(Cliente).filter(Cliente.id == cliente_id).first()


def get_cliente_by_usuario_id(db: Session, usuario_id: int) -> Cliente | None:
    """
    Obtiene un cliente por su usuario_id.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        usuario_id (int): ID del usuario asociado

    Returns:
        Cliente | None: Instancia del cliente si existe, None si no
    """
    return db.query(Cliente).filter(Cliente.usuario_id == usuario_id).first()


def update_cliente(db: Session, cliente: Cliente, commit: bool = True) -> Cliente:
    """
    Actualiza un cliente existente en la base de datos.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        cliente (Cliente): Instancia del cliente con los datos actualizados
        commit (bool): Si es True, ejecuta commit de la transacción

    Returns:
        Cliente: Instancia del cliente actualizado
    """
    db.merge(cliente)
    if commit:
        db.commit()
        db.refresh(cliente)
    return cliente

