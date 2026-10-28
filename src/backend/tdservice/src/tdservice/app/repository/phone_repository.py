from sqlalchemy.orm import Session

from tdservice.app.models.enums import EstadoTelefonoEnum, TipoTelefonoEnum
from tdservice.app.models.Telefono import Telefono
from tdservice.app.utils.pagination import paginate


def create_phone(db: Session, phone: Telefono, commit: bool = True) -> Telefono:
    """
    Crea un nuevo teléfono en la base de datos.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        phone (Telefono): Instancia del modelo Telefono a crear
        commit (bool): Si es True, ejecuta commit de la transacción

    Returns:
        Telefono: Instancia del teléfono creado
    """
    db.add(phone)
    if commit:
        db.commit()
        db.refresh(phone)
    return phone


def get_phone_by_id(db: Session, phone_id: int) -> Telefono | None:
    """
    Obtiene un teléfono por su ID.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        phone_id (int): ID del teléfono a buscar

    Returns:
        Telefono | None: Instancia del teléfono si existe, None si no
    """
    return db.query(Telefono).filter(Telefono.id == phone_id).first()


def update_phone(db: Session, phone: Telefono, commit: bool = True) -> Telefono:
    """
    Actualiza un teléfono existente en la base de datos.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        phone (Telefono): Instancia del teléfono con los datos actualizados
        commit (bool): Si es True, ejecuta commit de la transacción

    Returns:
        Telefono: Instancia del teléfono actualizado
    """
    db.merge(phone)
    if commit:
        db.commit()
        db.refresh(phone)
    return phone


def delete_phone(db: Session, phone_id: int, commit: bool = True) -> bool:
    """
    Elimina un teléfono de la base de datos.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        phone_id (int): ID del teléfono a eliminar
        commit (bool): Si es True, ejecuta commit de la transacción

    Returns:
        bool: True si se eliminó correctamente, False si no se encontró
    """
    phone = db.query(Telefono).filter(Telefono.id == phone_id).first()
    if phone:
        db.delete(phone)
        if commit:
            db.commit()
        return True
    return False


def get_phones_by_cliente_id(db: Session, cliente_id: int) -> list[Telefono]:
    """
    Obtiene todos los teléfonos asociados a un cliente.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        cliente_id (int): ID del cliente

    Returns:
        list[Telefono]: Lista de teléfonos del cliente
    """
    return db.query(Telefono).filter(Telefono.cliente_id == cliente_id).all()


def get_phones_by_proveedor_id(db: Session, proveedor_id: int) -> list[Telefono]:
    """
    Obtiene todos los teléfonos asociados a un proveedor.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        proveedor_id (int): ID del proveedor

    Returns:
        list[Telefono]: Lista de teléfonos del proveedor
    """
    return db.query(Telefono).filter(Telefono.proveedor_id == proveedor_id).all()


def get_phones_by_local_proveedor_id(db: Session, local_id: int) -> list[Telefono]:
    """
    Obtiene todos los teléfonos asociados a un local de proveedor.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        local_id (int): ID del local del proveedor

    Returns:
        list[Telefono]: Lista de teléfonos del local
    """
    return db.query(Telefono).filter(Telefono.local_proveedor_id == local_id).all()


def get_phones_with_filters(
    db: Session,
    page: int = 1,
    limit: int = 10,
    cliente_id: int | None = None,
    proveedor_id: int | None = None,
    local_proveedor_id: int | None = None,
    tipo_telefono: TipoTelefonoEnum | None = None,
    estado: EstadoTelefonoEnum | None = None,
    verificado: bool | None = None,
) -> tuple[list[Telefono], int]:
    """
    Obtiene teléfonos paginados con filtros aplicados.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        page (int): Número de página (default: 1)
        limit (int): Límite de resultados por página (default: 10)
        cliente_id (int | None): Filtro por ID de cliente
        proveedor_id (int | None): Filtro por ID de proveedor
        local_proveedor_id (int | None): Filtro por ID de local de proveedor
        tipo_telefono (TipoTelefonoEnum | None): Filtro por tipo de teléfono
        estado (EstadoTelefonoEnum | None): Filtro por estado
        verificado (bool | None): Filtro por verificación

    Returns:
        tuple[list[Telefono], int]: Tupla con (lista de teléfonos, total_count)
    """
    query = db.query(Telefono)

    if cliente_id is not None:
        query = query.filter(Telefono.cliente_id == cliente_id)

    if proveedor_id is not None:
        query = query.filter(Telefono.proveedor_id == proveedor_id)

    if local_proveedor_id is not None:
        query = query.filter(Telefono.local_proveedor_id == local_proveedor_id)

    if tipo_telefono is not None:
        query = query.filter(Telefono.tipo_telefono == tipo_telefono)

    if estado is not None:
        query = query.filter(Telefono.estado == estado)

    if verificado is not None:
        query = query.filter(Telefono.verificado == verificado)

    return paginate(query, page, limit)
