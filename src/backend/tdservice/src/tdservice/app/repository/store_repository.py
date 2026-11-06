from sqlalchemy.orm import Session

from tdservice.app.models.enums import EstadoLocalEnum, EstadoUsuarioEnum, TipoLocalEnum
from tdservice.app.models.Proveedor import LocalProveedor, Proveedor
from tdservice.app.models.Usuario import Usuario
from tdservice.app.utils.pagination import paginate
from tdservice.app.utils.launch_bonus import record_local_activation


def create_store(
    db: Session, store: LocalProveedor, commit: bool = True
) -> LocalProveedor:
    """
    Crea un nuevo store en la base de datos.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        store (LocalProveedor): Instancia del modelo LocalProveedor a crear
        commit (bool): Si es True, ejecuta commit de la transacción

    Returns:
        LocalProveedor: Instancia del store creado
    """
    db.add(store)
    db.flush()
    record_local_activation(db, store.id, store.proveedor_id)
    if commit:
        db.commit()
        db.refresh(store)
    return store


def get_store_by_id(db: Session, store_id: int) -> LocalProveedor | None:
    """
    Obtiene un store por su ID.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        store_id (int): ID del store a buscar

    Returns:
        LocalProveedor | None: Instancia del store si existe, None si no
    """
    return db.query(LocalProveedor).filter(LocalProveedor.id == store_id).first()


def update_store(
    db: Session, store: LocalProveedor, commit: bool = True
) -> LocalProveedor:
    """
    Actualiza un store existente en la base de datos.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        store (LocalProveedor): Instancia del store con los datos actualizados
        commit (bool): Si es True, ejecuta commit de la transacción

    Returns:
        LocalProveedor: Instancia del store actualizado
    """
    db.merge(store)
    if commit:
        db.commit()
        db.refresh(store)
    return store


def delete_store(db: Session, store_id: int, commit: bool = True) -> bool:
    """
    Elimina un store de la base de datos.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        store_id (int): ID del store a eliminar
        commit (bool): Si es True, ejecuta commit de la transacción

    Returns:
        bool: True si se eliminó correctamente, False si no se encontró
    """
    store = db.query(LocalProveedor).filter(LocalProveedor.id == store_id).first()
    if store:
        store.estado = EstadoLocalEnum.INACTIVO
        store.activo_recibir_solicitudes = False
        if commit:
            db.commit()
        return True
    return False


def get_stores_by_proveedor_id(
    db: Session, proveedor_id: int
) -> list[LocalProveedor]:
    """
    Obtiene todos los stores asociados a un proveedor.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        proveedor_id (int): ID del proveedor

    Returns:
        list[LocalProveedor]: Lista de stores del proveedor
    """
    return (
        db.query(LocalProveedor)
        .filter(LocalProveedor.proveedor_id == proveedor_id)
        .all()
    )


def get_stores_by_matriz_id(db: Session, matriz_id: int) -> list[LocalProveedor]:
    """
    Obtiene todos los stores (sucursales) asociados a una matriz.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        matriz_id (int): ID del store matriz

    Returns:
        list[LocalProveedor]: Lista de sucursales de la matriz
    """
    return (
        db.query(LocalProveedor).filter(LocalProveedor.matriz_id == matriz_id).all()
    )


def get_stores_with_filters(
    db: Session,
    page: int = 1,
    limit: int = 10,
    proveedor_id: int | None = None,
    matriz_id: int | None = None,
    tipo_local: TipoLocalEnum | None = None,
    estado: EstadoLocalEnum | None = None,
    activo_recibir_solicitudes: bool | None = None,
) -> tuple[list[LocalProveedor], int]:
    """
    Obtiene stores paginados con filtros aplicados.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        page (int): Número de página (default: 1)
        limit (int): Límite de resultados por página (default: 10)
        proveedor_id (int | None): Filtro por ID de proveedor
        matriz_id (int | None): Filtro por ID de matriz
        tipo_local (TipoLocalEnum | None): Filtro por tipo de local
        estado (EstadoLocalEnum | None): Filtro por estado
        activo_recibir_solicitudes (bool | None): Filtro por activo_recibir_solicitudes

    Returns:
        tuple[list[LocalProveedor], int]: Tupla con (lista de stores, total_count)
    """
    query = db.query(LocalProveedor)

    # Los locales de un proveedor suspendido no se listan. Se filtra por el
    # estado del usuario en vez de apagar sus locales: la suspension es
    # reversible y, si se mutara LocalProveedor.estado, al reactivar no se
    # sabria cuales estaban apagados por decision del propio proveedor.
    query = (
        query.join(Proveedor, LocalProveedor.proveedor_id == Proveedor.id)
        .join(Usuario, Proveedor.usuario_id == Usuario.id)
        .filter(Usuario.estado != EstadoUsuarioEnum.SUSPENDIDO_VOLUNTARIO)
    )

    if proveedor_id is not None:
        query = query.filter(LocalProveedor.proveedor_id == proveedor_id)

    if matriz_id is not None:
        query = query.filter(LocalProveedor.matriz_id == matriz_id)

    if tipo_local is not None:
        query = query.filter(LocalProveedor.tipo_local == tipo_local)

    if estado is not None:
        query = query.filter(LocalProveedor.estado == estado)

    if activo_recibir_solicitudes is not None:
        query = query.filter(
            LocalProveedor.activo_recibir_solicitudes == activo_recibir_solicitudes
        )

    return paginate(query, page, limit)

