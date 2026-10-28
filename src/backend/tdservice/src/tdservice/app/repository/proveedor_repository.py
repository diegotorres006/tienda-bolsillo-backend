
from sqlalchemy.orm import Session

from tdservice.app.models.Proveedor import Proveedor
from tdservice.app.models.Usuario import Usuario


def create_proveedor(
    db: Session, proveedor: Proveedor, commit: bool = True
) -> Proveedor:
    """
    Crea un nuevo proveedor en la base de datos.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        proveedor (Proveedor): Instancia del modelo Proveedor a crear
        commit (bool): Si es True, ejecuta commit de la transacción

    Returns:
        Proveedor: Instancia del proveedor creado
    """
    db.add(proveedor)
    if commit:
        db.commit()
        db.refresh(proveedor)
    return proveedor


def get_proveedor_by_id(db: Session, proveedor_id: int) -> Proveedor | None:
    """
    Obtiene un proveedor por su ID.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        proveedor_id (int): ID del proveedor a buscar

    Returns:
        Proveedor | None: Instancia del proveedor si existe, None si no
    """
    return db.query(Proveedor).filter(Proveedor.id == proveedor_id).first()


def get_proveedor_by_usuario_id(db: Session, usuario_id: int) -> Proveedor | None:
    """
    Obtiene un proveedor por su usuario_id.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        usuario_id (int): ID del usuario asociado

    Returns:
        Proveedor | None: Instancia del proveedor si existe, None si no
    """
    return db.query(Proveedor).filter(Proveedor.usuario_id == usuario_id).first()


def get_proveedor_operado_by_usuario_id(
    db: Session, usuario_id: int
) -> Proveedor | None:
    """Resuelve el Proveedor de un dueño o, si es una cuenta delegada de
    sucursal (Fase 2 / HU-2a), el de la red a la que pertenece su local."""
    proveedor = get_proveedor_by_usuario_id(db, usuario_id)
    if proveedor is not None:
        return proveedor

    usuario = db.query(Usuario).filter(Usuario.id == usuario_id).first()
    if usuario is None or usuario.local_operado is None:
        return None
    return usuario.local_operado.proveedor


def usuarios_de_la_red(db: Session, proveedor: Proveedor) -> list[int]:
    """IDs de Usuario de toda la red de un proveedor: el dueño más cada
    cuenta delegada de sucursal activa (Fase 2). Compartido entre notas
    internas y traspasos -- ambos necesitan "a quién le avisamos"."""
    from tdservice.app.models.enums import EstadoUsuarioEnum
    from tdservice.app.models.Proveedor import LocalProveedor

    ids = {proveedor.usuario_id}
    miembros = (
        db.query(Usuario.id)
        .join(LocalProveedor, LocalProveedor.id == Usuario.local_operado_id)
        .filter(
            LocalProveedor.proveedor_id == proveedor.id,
            Usuario.estado == EstadoUsuarioEnum.ACTIVO,
        )
        .all()
    )
    ids.update(uid for (uid,) in miembros)
    return list(ids)


def update_proveedor(
    db: Session, proveedor: Proveedor, commit: bool = True
) -> Proveedor:
    """
    Actualiza un proveedor existente en la base de datos.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        proveedor (Proveedor): Instancia del proveedor con los datos actualizados
        commit (bool): Si es True, ejecuta commit de la transacción

    Returns:
        Proveedor: Instancia del proveedor actualizado
    """
    db.merge(proveedor)
    if commit:
        db.commit()
        db.refresh(proveedor)
    return proveedor


def delete_proveedor(db: Session, proveedor_id: int, commit: bool = True) -> bool:
    """
    Elimina un proveedor de la base de datos.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        proveedor_id (int): ID del proveedor a eliminar
        commit (bool): Si es True, ejecuta commit de la transacción

    Returns:
        bool: True si se eliminó correctamente, False si no se encontró
    """
    proveedor = db.query(Proveedor).filter(Proveedor.id == proveedor_id).first()
    if proveedor:
        db.delete(proveedor)
        if commit:
            db.commit()
        return True
    return False
