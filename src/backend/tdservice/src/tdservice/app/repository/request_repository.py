from datetime import date, datetime, timedelta
from decimal import Decimal

from sqlalchemy import func, or_, select, text
from sqlalchemy.dialects.postgresql import insert as pg_insert
from sqlalchemy.orm import Session, joinedload, selectinload

from tdservice.app.models import (
    Categoria,
    ClienteDireccion,
    EstadoSolicitudEnum,
    ImagenSolicitud,
    ProveedorCategoria,
    Solicitud,
    SolicitudCategoria,
    TipoSolicitudEnum,
)
from tdservice.app.models.enums import (
    ESTADOS_OFERTA_PENDIENTE_PAGO,
    EstadoTransaccionEnum,
)
from tdservice.app.models.Oferta import Oferta
from tdservice.app.models.Proveedor import Proveedor
from tdservice.app.models.Solicitud import RADIO_BUSQUEDA_DEFECTO_KM
from tdservice.app.models.SolicitudDescartada import SolicitudDescartada
from tdservice.app.models.SolicitudProveedorAvisado import (
    SolicitudProveedorAvisado,
)
from tdservice.app.models.Transaccion import Transaccion
from tdservice.app.repository.parametro_sistema_repository import get_valor
from tdservice.app.repository.proveedor_cercania_repository import (
    filtro_solicitudes_alcanzables,
)
from tdservice.app.utils.imagen_policy import construir_imagenes
from tdservice.app.utils.pagination import paginate


def get_active_categories_by_ids(db: Session, categoria_ids: list[int]) -> list[Categoria]:
    """Return active categories matching the provided IDs."""
    if not categoria_ids:
        return []

    unique_ids = list(dict.fromkeys(categoria_ids))
    return (
        db.query(Categoria)
        .options(joinedload(Categoria.sector))
        .filter(
            Categoria.id.in_(unique_ids),
            Categoria.estado == "ACTIVO",
        )
        .all()
    )


def get_requests_by_cliente_id(
    db: Session,
    cliente_id: int,
    page: int = 1,
    limit: int = 10,
    estados: list[str] | None = None,
) -> tuple[list[Solicitud], int]:
    """
    Obtiene las solicitudes de un cliente con paginación.

    Consulta las solicitudes filtradas por cliente_id, ordenadas por
    fecha de creación descendente, y aplica paginación.

    Args:
        db: Sesión activa de SQLAlchemy
        cliente_id: ID del cliente
        page: Número de página (empezando en 1)
        limit: Cantidad de elementos por página
        estados: Lista de estados a filtrar (None = todos)

    Returns:
        Tupla con (lista de solicitudes, total de solicitudes)
    """
    offset = (page - 1) * limit

    base_filter = [Solicitud.cliente_id == cliente_id]
    if estados:
        base_filter.append(Solicitud.estado.in_(estados))

    solicitudes = (
        db.query(Solicitud)
        .options(
            selectinload(Solicitud.categorias),
            selectinload(Solicitud.cliente_direccion).selectinload(
                ClienteDireccion.provincia
            ),
            selectinload(Solicitud.cliente_direccion).selectinload(
                ClienteDireccion.canton
            ),
            selectinload(Solicitud.cliente_direccion).selectinload(
                ClienteDireccion.parroquia
            ),
        )
        .filter(*base_filter)
        .order_by(Solicitud.created_at.desc())
        .offset(offset)
        .limit(limit)
        .all()
    )

    total_count = (
        db.query(func.count(Solicitud.id))
        .filter(*base_filter)
        .scalar()
    )

    return solicitudes, total_count


def get_all_active_requests(
    db: Session, page: int = 1, limit: int = 10
) -> tuple[list[Solicitud], int]:
    """
    Obtiene todas las solicitudes activas con paginación.

    Este endpoint es utilizado por los proveedores para ver todas las solicitudes
    activas en el sistema a las que pueden responder con ofertas.

    Consulta todas las solicitudes activas, ordenadas por
    fecha de creación descendente, y aplica paginación.

    Args:
        db: Sesión activa de SQLAlchemy
        page: Número de página (empezando en 1)
        limit: Cantidad de elementos por página

    Returns:
        Tupla con (lista de solicitudes, total de solicitudes)
    """
    offset = (page - 1) * limit

    solicitudes = (
        db.query(Solicitud)
        .options(
            selectinload(Solicitud.categorias),
            selectinload(Solicitud.cliente_direccion).selectinload(
                ClienteDireccion.provincia
            ),
            selectinload(Solicitud.cliente_direccion).selectinload(
                ClienteDireccion.canton
            ),
            selectinload(Solicitud.cliente_direccion).selectinload(
                ClienteDireccion.parroquia
            ),
        )
        .filter(Solicitud.estado == EstadoSolicitudEnum.ACTIVO)
        .order_by(Solicitud.created_at.desc())
        .offset(offset)
        .limit(limit)
        .all()
    )

    total_count = (
        db.query(func.count(Solicitud.id))
        .filter(Solicitud.estado == EstadoSolicitudEnum.ACTIVO)
        .scalar()
    )

    return solicitudes, total_count


def get_filtered_requests(
    db: Session,
    proveedor_id: int | None = None,
    page: int = 1,
    limit: int = 10,
    exclude_solicitud_ids: list[int] | None = None,
    estado: EstadoSolicitudEnum | None = None,
    tipo_solicitud: TipoSolicitudEnum | None = None,
    fecha_desde: date | None = None,
    fecha_hasta: date | None = None,
    solo_vigentes: bool = True,
    orden: str = "recientes",
) -> tuple[list[Solicitud], int]:
    """
    Obtiene solicitudes con filtros avanzados para proveedores.

    Args:
        db: Sesión activa de SQLAlchemy
        proveedor_id: ID del proveedor autenticado para segmentar por categorias
        page: Número de página (empezando en 1)
        limit: Cantidad de elementos por página
        exclude_solicitud_ids: IDs de solicitudes a excluir (ej: donde ya hay oferta)
        estado: Filtrar por estado específico (default: ACTIVO si no se especifica)
        tipo_solicitud: Filtrar por tipo (PRODUCTO o SERVICIO)
        fecha_desde: Solicitudes creadas desde esta fecha
        fecha_hasta: Solicitudes creadas hasta esta fecha
        solo_vigentes: Excluir solicitudes expiradas (default: True)
        orden: Ordenamiento - "recientes", "antiguos", "por_vencer"

    Returns:
        Tupla con (lista de solicitudes, total de solicitudes)
    """
    offset = (page - 1) * limit

    query = db.query(Solicitud).options(
        selectinload(Solicitud.categorias),
        selectinload(Solicitud.cliente_direccion).selectinload(
            ClienteDireccion.provincia
        ),
        selectinload(Solicitud.cliente_direccion).selectinload(
            ClienteDireccion.canton
        ),
        selectinload(Solicitud.cliente_direccion).selectinload(
            ClienteDireccion.parroquia
        ),
    )
    count_query = db.query(func.count(Solicitud.id))

    # Segmentación por categorias del proveedor (incluye compatibilidad con categoria_id legacy)
    if proveedor_id is not None:
        provider_category_ids = select(ProveedorCategoria.categoria_id).where(
            ProveedorCategoria.proveedor_id == proveedor_id
        )
        requests_by_categories = select(SolicitudCategoria.solicitud_id).where(
            SolicitudCategoria.categoria_id.in_(provider_category_ids)
        )
        category_filter = or_(
            Solicitud.categoria_id.in_(provider_category_ids),
            Solicitud.id.in_(requests_by_categories),
        )
        query = query.filter(category_filter)
        count_query = count_query.filter(category_filter)

        # El radio del pedido gobierna también lo que el proveedor ve, no solo
        # lo que se le notifica. Va sobre las dos consultas: aplicado solo a
        # `query`, el total y el offset seguirían contando pedidos que el
        # proveedor no puede atender.
        radio_filter = filtro_solicitudes_alcanzables(
            db, proveedor_id, estado=estado or EstadoSolicitudEnum.ACTIVO
        )
        query = query.filter(radio_filter)
        count_query = count_query.filter(radio_filter)

    if estado:
        query = query.filter(Solicitud.estado == estado)
        count_query = count_query.filter(Solicitud.estado == estado)
    else:
        query = query.filter(Solicitud.estado == EstadoSolicitudEnum.ACTIVO)
        count_query = count_query.filter(Solicitud.estado == EstadoSolicitudEnum.ACTIVO)

    if exclude_solicitud_ids:
        query = query.filter(Solicitud.id.not_in(exclude_solicitud_ids))
        count_query = count_query.filter(Solicitud.id.not_in(exclude_solicitud_ids))

    if tipo_solicitud:
        query = query.filter(Solicitud.tipo_solicitud == tipo_solicitud)
        count_query = count_query.filter(Solicitud.tipo_solicitud == tipo_solicitud)

    if fecha_desde:
        fecha_desde_dt = datetime.combine(fecha_desde, datetime.min.time())
        query = query.filter(Solicitud.created_at >= fecha_desde_dt)
        count_query = count_query.filter(Solicitud.created_at >= fecha_desde_dt)

    if fecha_hasta:
        fecha_hasta_dt = datetime.combine(fecha_hasta, datetime.max.time())
        query = query.filter(Solicitud.created_at <= fecha_hasta_dt)
        count_query = count_query.filter(Solicitud.created_at <= fecha_hasta_dt)

    if solo_vigentes:
        now = datetime.now()
        query = query.filter(
            (Solicitud.fecha_expiracion.is_(None)) | (Solicitud.fecha_expiracion > now)
        )
        count_query = count_query.filter(
            (Solicitud.fecha_expiracion.is_(None)) | (Solicitud.fecha_expiracion > now)
        )

    if orden == "recientes":
        query = query.order_by(Solicitud.created_at.desc())
    elif orden == "antiguos":
        query = query.order_by(Solicitud.created_at.asc())
    elif orden == "por_vencer":
        # Primero las que tienen fecha de expiración, ordenadas por fecha más próxima
        query = query.order_by(
            Solicitud.fecha_expiracion.is_(None),  # NULL al final
            Solicitud.fecha_expiracion.asc(),
        )
    else:
        query = query.order_by(Solicitud.created_at.desc())

    solicitudes = query.offset(offset).limit(limit).all()
    total_count = count_query.scalar()

    return solicitudes, total_count


def get_cliente_direccion_by_id(
    db: Session,
    cliente_id: int,
    cliente_direccion_id: int,
) -> ClienteDireccion | None:
    return (
        db.query(ClienteDireccion)
        .filter(
            ClienteDireccion.id == cliente_direccion_id,
            ClienteDireccion.cliente_id == cliente_id,
        )
        .first()
    )


def reemplazar_imagenes(
    db: Session, solicitud: Solicitud, fotos_base64: list[str]
) -> None:
    """Deja el pedido exactamente con las fotos recibidas, en ese orden.

    La portada se suelta antes de tocar la colección: `solicitudes.imagen_id`
    apunta a una de las filas que están por borrarse, y sin esto el DELETE
    choca contra su propia clave foránea.
    """
    solicitud.imagen_id = None
    db.flush()

    solicitud.imagenes = construir_imagenes(
        ImagenSolicitud, fotos_base64, solicitud_id=solicitud.id
    )
    db.flush()

    solicitud.imagen_id = solicitud.imagenes[0].id if solicitud.imagenes else None


def create_solicitud(
    db: Session,
    cliente_id: int,
    titulo: str,
    descripcion: str,
    fotos_base64: list[str] | None = None,
    latitud: Decimal | None = None,
    longitud: Decimal | None = None,
    tipo_solicitud: TipoSolicitudEnum = TipoSolicitudEnum.PRODUCTO,
    categoria_ids: list[int] | None = None,
    categoria_otro: str | None = None,
    radio_busqueda_km: Decimal | None = None,
    fecha_expiracion: datetime | None = None,
    cliente_direccion_id: int | None = None,
    referencia_entrega: str | None = None,
    calle_principal: str | None = None,
    calle_secundaria: str | None = None,
    numero_casa: str | None = None,
) -> Solicitud:
    """
    Create a new request (solicitud) with item list image stored separately.

    Creates a new request record in the database with the provided information,
    storing the image as base64 encoded data directly in the database. The request
    type defaults to PRODUCTO and status defaults to ACTIVO.

    Args:
        db: Active SQLAlchemy session
        cliente_id: ID of the customer creating the request
        titulo: Title of the request
        descripcion: Description of the items needed
        fotos_base64: Fotos del pedido en base64, en el orden que eligió el cliente
        latitud: Customer's latitude coordinate
        longitud: Customer's longitude coordinate
        tipo_solicitud: Request type (PRODUCTO o SERVICIO)
        categoria_ids: Selected category IDs for this request
        categoria_otro: Free text for "Otro" category
        radio_busqueda_km: Search radius in kilometers (default: 5.00)
        fecha_expiracion: Optional expiration date for the request
        cliente_direccion_id: Delivery address selected/created by client

    Returns:
        Solicitud: The created request object

    Raises:
        IntegrityError: If database constraints are violated
    """
    if radio_busqueda_km is None:
        radio_busqueda_km = Decimal(
            str(get_valor(db, "radio_busqueda_km", RADIO_BUSQUEDA_DEFECTO_KM))
        )

    created_at = datetime.now()

    if fecha_expiracion is None:
        dias = get_valor(db, "expiracion_solicitud_dias", 3)
        fecha_expiracion = created_at + timedelta(days=dias)

    solicitud = Solicitud(
        cliente_id=cliente_id,
        titulo=titulo,
        descripcion=descripcion,
        tipo_solicitud=tipo_solicitud,
        cliente_direccion_id=cliente_direccion_id,
        latitud=latitud,
        longitud=longitud,
        referencia_entrega=referencia_entrega,
        calle_principal=calle_principal,
        calle_secundaria=calle_secundaria,
        numero_casa=numero_casa,
        categoria_id=categoria_ids[0] if categoria_ids else None,
        categoria_otro=categoria_otro,
        radio_busqueda_km=radio_busqueda_km,
        # Se sella acá y no se vuelve a tocar salvo que el cliente elija otro:
        # el descubrimiento mueve radio_busqueda_km, y sin esta copia
        # republicar no tendría a dónde volver.
        radio_busqueda_inicial_km=radio_busqueda_km,
        fecha_expiracion=fecha_expiracion,
        estado=EstadoSolicitudEnum.ACTIVO,
        created_at=created_at,
        updated_at=created_at,
    )

    if categoria_ids:
        categorias = get_active_categories_by_ids(db, categoria_ids)
        solicitud.categorias = categorias

    db.add(solicitud)
    # Las imágenes cuelgan del pedido, así que necesitan su id antes de
    # existir; el pedido nace sin portada y se la asigna reemplazar_imagenes.
    db.flush()
    reemplazar_imagenes(db, solicitud, fotos_base64 or [])

    db.commit()
    db.refresh(solicitud)

    return solicitud


def get_solicitud_by_id(db: Session, solicitud_id: int) -> Solicitud | None:
    """Fetch a solicitud by its ID.

    Args:
        db: Active SQLAlchemy session
        solicitud_id: Request ID

    Returns:
        The `Solicitud` instance or `None` if not found.
    """
    return (
        db.query(Solicitud)
        .options(
            selectinload(Solicitud.categorias),
            selectinload(Solicitud.cliente_direccion).selectinload(
                ClienteDireccion.provincia
            ),
            selectinload(Solicitud.cliente_direccion).selectinload(
                ClienteDireccion.canton
            ),
            selectinload(Solicitud.cliente_direccion).selectinload(
                ClienteDireccion.parroquia
            ),
        )
        .filter(Solicitud.id == solicitud_id)
        .first()
    )


def get_solicitud_by_id_for_update(db: Session, solicitud_id: int) -> Solicitud | None:
    """Igual que `get_solicitud_by_id`, pero bloquea la fila (SELECT FOR
    UPDATE). Usado por accept_offer: si el mismo cliente acepta dos ofertas
    a la vez desde dos dispositivos, uno espera acá y al obtener el lock ve
    la solicitud ya ACEPTADA por el otro, en vez de que ambos pasen el
    chequeo de estado antes de que cualquiera confirme."""
    return (
        db.query(Solicitud)
        .options(
            selectinload(Solicitud.categorias),
            selectinload(Solicitud.cliente_direccion).selectinload(
                ClienteDireccion.provincia
            ),
            selectinload(Solicitud.cliente_direccion).selectinload(
                ClienteDireccion.canton
            ),
            selectinload(Solicitud.cliente_direccion).selectinload(
                ClienteDireccion.parroquia
            ),
        )
        .filter(Solicitud.id == solicitud_id)
        .with_for_update()
        .first()
    )


def get_dismissed_solicitud_ids(db: Session, proveedor_id: int) -> list[int]:
    """IDs de solicitudes que este proveedor ya descartó (no debe volver a
    verlas en su listado de disponibles)."""
    dismissed = (
        db.query(SolicitudDescartada.solicitud_id)
        .filter(SolicitudDescartada.proveedor_id == proveedor_id)
        .all()
    )
    return [d.solicitud_id for d in dismissed]


def create_solicitud_descartada(
    db: Session, proveedor_id: int, solicitud_id: int
) -> SolicitudDescartada:
    """Registra que un proveedor descartó una solicitud. Idempotente: si ya
    existía el registro, lo devuelve tal cual en vez de duplicarlo."""
    existente = (
        db.query(SolicitudDescartada)
        .filter(
            SolicitudDescartada.proveedor_id == proveedor_id,
            SolicitudDescartada.solicitud_id == solicitud_id,
        )
        .first()
    )
    if existente:
        return existente

    descarte = SolicitudDescartada(
        proveedor_id=proveedor_id, solicitud_id=solicitud_id
    )
    db.add(descarte)
    db.commit()
    db.refresh(descarte)
    return descarte


def usuarios_ya_avisados(db: Session, solicitud_id: int) -> set[int]:
    """A qué usuarios ya les salió el aviso de este pedido."""
    filas = (
        db.query(SolicitudProveedorAvisado.usuario_id)
        .filter(SolicitudProveedorAvisado.solicitud_id == solicitud_id)
        .all()
    )
    return {usuario_id for (usuario_id,) in filas}


def registrar_proveedores_avisados(
    db: Session, solicitud_id: int, usuario_ids: list[int] | set[int]
) -> None:
    """Deja constancia de a quién se le mandó el aviso de este pedido.

    ON CONFLICT en vez de consultar y filtrar: el job corre cada minuto y dos
    pasadas simultáneas sobre el mismo pedido llegarían acá con la misma
    lista, y la carrera terminaría en IntegrityError en vez de en un no-op.
    """
    if not usuario_ids:
        return

    db.execute(
        pg_insert(SolicitudProveedorAvisado)
        .values(
            [
                {"solicitud_id": solicitud_id, "usuario_id": usuario_id}
                for usuario_id in usuario_ids
            ]
        )
        .on_conflict_do_nothing(constraint="uq_solicitud_proveedor_avisado")
    )
    db.commit()


def limpiar_proveedores_avisados(db: Session, solicitud_id: int) -> None:
    """Borra el historial de avisos del pedido: republicarlo abre una vuelta
    nueva y los mismos negocios tienen que poder volver a enterarse.

    No hace commit -- el caller controla la transacción.
    """
    db.query(SolicitudProveedorAvisado).filter(
        SolicitudProveedorAvisado.solicitud_id == solicitud_id
    ).delete(synchronize_session=False)


def update_solicitud(
    db: Session,
    solicitud: Solicitud,
    *,
    titulo: str | None = None,
    descripcion: str | None = None,
    fotos_base64: list[str] | None = None,
    latitud: Decimal | None = None,
    longitud: Decimal | None = None,
    radio_busqueda_km: Decimal | None = None,
    fecha_expiracion: datetime | None = None,
    tipo_solicitud: TipoSolicitudEnum | None = None,
    categoria_ids: list[int] | None = None,
    categoria_otro: str | None = None,
    cliente_direccion_id: int | None = None,
    apply_cliente_direccion: bool = False,
    referencia_entrega: str | None = None,
    calle_principal: str | None = None,
    calle_secundaria: str | None = None,
    numero_casa: str | None = None,
) -> Solicitud:
    """Update mutable fields of a solicitud and persist changes.

    Only non-None parameters are applied.

    Args:
        db: Active SQLAlchemy session
        solicitud: The solicitud instance to update
        titulo: New title
        descripcion: New description
        fotos_base64: Reemplazo completo de las fotos, en orden; None las deja como están
        latitud: New latitude
        longitud: New longitude
        radio_busqueda_km: New search radius
        fecha_expiracion: New expiration datetime
        tipo_solicitud: New request type
        categoria_ids: New set of selected categories
        categoria_otro: New free text for category "Otro"

    Returns:
        Updated `Solicitud` instance.
    """
    if titulo is not None:
        solicitud.titulo = titulo
    if descripcion is not None:
        solicitud.descripcion = descripcion
    if fotos_base64 is not None:
        reemplazar_imagenes(db, solicitud, fotos_base64)
    if latitud is not None:
        solicitud.latitud = latitud
    if longitud is not None:
        solicitud.longitud = longitud
        # El cantón derivado pertenece a la coordenada anterior; se vuelve a
        # resolver en segundo plano tras mover el punto.
        solicitud.canton_id = None
    if referencia_entrega is not None:
        solicitud.referencia_entrega = referencia_entrega
    if calle_principal is not None:
        solicitud.calle_principal = calle_principal
    if calle_secundaria is not None:
        solicitud.calle_secundaria = calle_secundaria
    if numero_casa is not None:
        solicitud.numero_casa = numero_casa
    if radio_busqueda_km is not None:
        solicitud.radio_busqueda_km = radio_busqueda_km
        # Mandarlo en una edición es elegirlo de nuevo; el punto de partida
        # pasa a ser ese. Las ampliaciones automáticas no llegan por acá.
        solicitud.radio_busqueda_inicial_km = radio_busqueda_km
    if fecha_expiracion is not None:
        solicitud.fecha_expiracion = fecha_expiracion
    if tipo_solicitud is not None:
        solicitud.tipo_solicitud = tipo_solicitud
    if categoria_ids is not None:
        categorias = get_active_categories_by_ids(db, categoria_ids)
        solicitud.categorias = categorias
        solicitud.categoria_id = categoria_ids[0] if categoria_ids else None
    if categoria_otro is not None:
        solicitud.categoria_otro = categoria_otro
    if apply_cliente_direccion:
        solicitud.cliente_direccion_id = cliente_direccion_id

    solicitud.updated_at = datetime.now()
    db.add(solicitud)
    db.commit()
    db.refresh(solicitud)
    return solicitud


def delete_solicitud(db: Session, solicitud: Solicitud) -> None:
    """Hard-delete a solicitud and all its related data in cascade order.

    Args:
        db: Active SQLAlchemy session
        solicitud: The solicitud instance to delete
    """
    from tdservice.app.models import DetalleOferta, Oferta

    ofertas = db.query(Oferta).filter(Oferta.solicitud_id == solicitud.id).all()
    oferta_ids = [o.id for o in ofertas]

    if oferta_ids:
        db.execute(
            text("DELETE FROM ordenes WHERE oferta_id = ANY(:oferta_ids)"),
            {"oferta_ids": oferta_ids},
        )

        db.query(DetalleOferta).filter(DetalleOferta.oferta_id.in_(oferta_ids)).delete()

    db.query(Oferta).filter(Oferta.solicitud_id == solicitud.id).delete()

    # Soltar la portada antes de borrar: apunta a una fila de
    # imagenes_solicitudes, que el ON DELETE CASCADE se lleva con el pedido.
    solicitud.imagen_id = None
    db.flush()

    db.delete(solicitud)
    db.commit()


def close_expired_requests(db: Session, now: datetime | None = None) -> list[int]:
    """
    Cierra automáticamente las solicitudes que hayan superado su fecha de expiración.

    Retorna la lista de IDs de solicitudes cerradas para que el servicio pueda
    bloquear sus chats asociados.
    """
    if now is None:
        now = datetime.now()

    # Paso 1: obtener IDs antes del bulk-update
    expired_ids = [
        row[0] for row in db.query(Solicitud.id).filter(
            Solicitud.estado == EstadoSolicitudEnum.ACTIVO,
            Solicitud.fecha_expiracion.is_not(None),
            Solicitud.fecha_expiracion <= now,
        ).all()
    ]
    if not expired_ids:
        return []

    # Paso 2: bulk-update
    db.query(Solicitud).filter(Solicitud.id.in_(expired_ids)).update(
        {
            "estado": EstadoSolicitudEnum.EXPIRADA,
            "fecha_cierre": now,
            "updated_at": now,
        },
        synchronize_session=False,
    )
    db.commit()
    return expired_ids


def get_ofertas_aceptadas_pendientes_pago(
    db: Session, cliente_id: int, page: int, limit: int
) -> tuple[list, int]:
    """
    Retorna en una sola query las ofertas ACEPTADAS de solicitudes ACEPTADAS
    del cliente, con el nombre del proveedor incluido.
    """
    query = (
        db.query(
            Solicitud.id.label("solicitud_id"),
            Solicitud.titulo.label("solicitud_titulo"),
            Oferta.id.label("oferta_id"),
            Oferta.proveedor_id.label("proveedor_id"),
            func.coalesce(Proveedor.nombre_comercial, Proveedor.razon_social).label(
                "nombre_proveedor"
            ),
            func.coalesce(Oferta.total_final, Oferta.total).label("monto_total"),
            Oferta.tipo_entrega_seleccionado.label("tipo_entrega_seleccionado"),
            Oferta.fecha_aceptacion.label("fecha_aceptacion"),
            Oferta.fecha_vencimiento_reserva.label("fecha_vencimiento_reserva"),
            Oferta.created_at.label("created_at"),
        )
        .join(Oferta, Oferta.solicitud_id == Solicitud.id)
        .join(Proveedor, Proveedor.id == Oferta.proveedor_id)
        .outerjoin(
            Transaccion,
            (Transaccion.orden_id == Oferta.id)
            & (Transaccion.estado != EstadoTransaccionEnum.CANCELADO),
        )
        .filter(
            Solicitud.cliente_id == cliente_id,
            Solicitud.estado == EstadoSolicitudEnum.ACEPTADA,
            Oferta.estado.in_(ESTADOS_OFERTA_PENDIENTE_PAGO),
            Transaccion.id.is_(None),
        )
        .order_by(
            Oferta.fecha_aceptacion.desc().nullslast(),
            Oferta.created_at.desc(),
        )
    )
    return paginate(query, page, limit)
