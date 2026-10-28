from sqlalchemy.orm import Session

from tdservice.app.models.Direccion import Direccion
from tdservice.app.models.enums import EstadoDireccionEnum, TipoDireccionEnum
from tdservice.app.utils.pagination import paginate


def create_address(db: Session, address: Direccion, commit: bool = True) -> Direccion:
    """
    Crea una nueva dirección en la base de datos.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        address (Direccion): Instancia del modelo Direccion a crear
        commit (bool): Si es True, ejecuta commit de la transacción

    Returns:
        Direccion: Instancia de la dirección creada
    """
    db.add(address)
    if commit:
        db.commit()
        db.refresh(address)
    return address


def get_address_by_id(db: Session, address_id: int) -> Direccion | None:
    """
    Obtiene una dirección por su ID.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        address_id (int): ID de la dirección a buscar

    Returns:
        Direccion | None: Instancia de la dirección si existe, None si no
    """
    return db.query(Direccion).filter(Direccion.id == address_id).first()


def update_address(db: Session, address: Direccion, commit: bool = True) -> Direccion:
    """
    Actualiza una dirección existente en la base de datos.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        address (Direccion): Instancia de la dirección con los datos actualizados
        commit (bool): Si es True, ejecuta commit de la transacción

    Returns:
        Direccion: Instancia de la dirección actualizada
    """
    db.merge(address)
    if commit:
        db.commit()
        db.refresh(address)
    return address


def delete_address(db: Session, address_id: int, commit: bool = True) -> bool:
    """
    Elimina una dirección de la base de datos.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        address_id (int): ID de la dirección a eliminar
        commit (bool): Si es True, ejecuta commit de la transacción

    Returns:
        bool: True si se eliminó correctamente, False si no se encontró
    """
    address = db.query(Direccion).filter(Direccion.id == address_id).first()
    if address:
        db.delete(address)
        if commit:
            db.commit()
        return True
    return False


def get_addresses_by_cliente_id(db: Session, cliente_id: int) -> list[Direccion]:
    """
    Obtiene todas las direcciones asociadas a un cliente.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        cliente_id (int): ID del cliente

    Returns:
        list[Direccion]: Lista de direcciones del cliente
    """
    return db.query(Direccion).filter(Direccion.cliente_id == cliente_id).all()


def get_addresses_by_proveedor_id(db: Session, proveedor_id: int) -> list[Direccion]:
    """
    Obtiene todas las direcciones asociadas a un proveedor.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        proveedor_id (int): ID del proveedor

    Returns:
        list[Direccion]: Lista de direcciones del proveedor
    """
    return db.query(Direccion).filter(Direccion.proveedor_id == proveedor_id).all()


def get_addresses_by_local_proveedor_id(db: Session, local_id: int) -> list[Direccion]:
    """
    Obtiene todas las direcciones asociadas a un local de proveedor.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        local_id (int): ID del local del proveedor

    Returns:
        list[Direccion]: Lista de direcciones del local
    """
    return db.query(Direccion).filter(Direccion.local_proveedor_id == local_id).all()


def get_addresses_with_filters(
    db: Session,
    page: int = 1,
    limit: int = 10,
    cliente_id: int | None = None,
    proveedor_id: int | None = None,
    local_proveedor_id: int | None = None,
    tipo_direccion: TipoDireccionEnum | None = None,
    estado: EstadoDireccionEnum | None = None,
    es_principal: bool | None = None,
) -> tuple[list[Direccion], int]:
    """
    Obtiene direcciones paginadas con filtros aplicados.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        page (int): Número de página (default: 1)
        limit (int): Límite de resultados por página (default: 10)
        cliente_id (int | None): Filtro por ID de cliente
        proveedor_id (int | None): Filtro por ID de proveedor
        local_proveedor_id (int | None): Filtro por ID de local de proveedor
        tipo_direccion (TipoDireccionEnum | None): Filtro por tipo de dirección
        estado (EstadoDireccionEnum | None): Filtro por estado
        es_principal (bool | None): Filtro por dirección principal

    Returns:
        tuple[list[Direccion], int]: Tupla con (lista de direcciones, total_count)
    """
    query = db.query(Direccion)

    if cliente_id is not None:
        query = query.filter(Direccion.cliente_id == cliente_id)

    if proveedor_id is not None:
        query = query.filter(Direccion.proveedor_id == proveedor_id)

    if local_proveedor_id is not None:
        query = query.filter(Direccion.local_proveedor_id == local_proveedor_id)

    if tipo_direccion is not None:
        query = query.filter(Direccion.tipo_direccion == tipo_direccion)

    if estado is not None:
        query = query.filter(Direccion.estado == estado)

    if es_principal is not None:
        query = query.filter(Direccion.es_principal == es_principal)

    return paginate(query, page, limit)

