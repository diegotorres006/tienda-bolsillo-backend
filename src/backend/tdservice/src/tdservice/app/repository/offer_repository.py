from datetime import date

from sqlalchemy import func
from sqlalchemy.orm import Session, joinedload, selectinload

from tdservice.app.models.ClienteDireccion import ClienteDireccion
from tdservice.app.models.Direccion import Direccion
from tdservice.app.models.enums import (
    ESTADOS_OFERTA_VISIBLES_EN_SOLICITUD,
    EstadoOfertaEnum,
)
from tdservice.app.models.Oferta import Oferta
from tdservice.app.models.Proveedor import LocalProveedor
from tdservice.app.models.Solicitud import Solicitud


def create_offer(db: Session, offer: Oferta, commit: bool = True) -> Oferta:
    db.add(offer)
    if commit:
        db.commit()
        db.refresh(offer)
    else:
        db.flush()
    return offer


def get_offer_by_id(db: Session, offer_id: int) -> Oferta | None:
    """Oferta con todas las relaciones cargadas (local, direcciones, proveedor, detalles)."""
    return (
        db.query(Oferta)
        .options(
            joinedload(Oferta.local)
            .selectinload(LocalProveedor.direcciones),
            joinedload(Oferta.proveedor),
            selectinload(Oferta.detalles),
        )
        .filter(Oferta.id == offer_id)
        .first()
    )


def get_offer_by_id_for_update(db: Session, offer_id: int) -> Oferta | None:
    """Bloquea la fila de la oferta (SELECT ... FOR UPDATE) para serializar
    contra otras transacciones concurrentes sobre la misma oferta (jobs de
    expiración, accept_offer, confirmar/rechazar). Sin joinedload a propósito:
    Postgres no permite FOR UPDATE sobre el lado nullable de un outer join;
    `oferta.solicitud`/`oferta.proveedor` siguen disponibles vía lazy-load."""
    return (
        db.query(Oferta)
        .filter(Oferta.id == offer_id)
        .with_for_update()
        .first()
    )


def get_offer_by_id_for_entrega(db: Session, offer_id: int) -> Oferta | None:
    """Oferta con solicitud, dirección de cliente/manual y direcciones del local cargadas."""
    return (
        db.query(Oferta)
        .options(
            joinedload(Oferta.solicitud).joinedload(Solicitud.cliente_direccion).options(
                joinedload(ClienteDireccion.provincia),
                joinedload(ClienteDireccion.canton),
                joinedload(ClienteDireccion.parroquia),
            ),
            joinedload(Oferta.local)
            .selectinload(LocalProveedor.direcciones)
            .options(
                selectinload(Direccion.provincia),
                selectinload(Direccion.canton),
                selectinload(Direccion.parroquia),
            ),
        )
        .filter(Oferta.id == offer_id)
        .first()
    )


def update_offer(db: Session, offer: Oferta, commit: bool = True) -> Oferta:
    if commit:
        db.commit()
        db.refresh(offer)
    else:
        db.flush()
    return offer


def get_offers_by_proveedor_id(
    db: Session,
    proveedor_id: int,
    page: int = 1,
    limit: int = 10,
    estados: list[EstadoOfertaEnum] | None = None,
    solicitud_id: int | None = None,
    fecha_desde: date | None = None,
    fecha_hasta: date | None = None,
    local_id: int | None = None,
) -> tuple[list[Oferta], int]:
    """
    Obtiene las ofertas de un proveedor con paginación y filtro opcional por estado.

    Consulta las ofertas filtradas por proveedor_id, opcionalmente por uno o
    varios estados, ordenadas por fecha de creación descendente, y aplica
    paginación.

    Args:
        db: Sesión activa de SQLAlchemy
        proveedor_id: ID del proveedor
        page: Número de página (empezando en 1)
        limit: Cantidad de elementos por página
        estados: Estados opcionales para filtrar las ofertas (None para todas)
        solicitud_id: ID de solicitud opcional para filtrar (None para todas)

    Returns:
        Tupla con (lista de ofertas, total de ofertas)
    """
    offset = (page - 1) * limit

    query = db.query(Oferta).filter(Oferta.proveedor_id == proveedor_id)

    if local_id is not None:
        query = query.filter(Oferta.local_id == local_id)

    if estados:
        query = query.filter(Oferta.estado.in_(estados))

    if solicitud_id is not None:
        query = query.filter(Oferta.solicitud_id == solicitud_id)

    if fecha_desde is not None:
        query = query.filter(Oferta.created_at >= fecha_desde)
    if fecha_hasta is not None:
        query = query.filter(Oferta.created_at <= fecha_hasta)

    ofertas = query.order_by(Oferta.created_at.desc()).offset(offset).limit(limit).all()

    count_query = db.query(func.count(Oferta.id)).filter(
        Oferta.proveedor_id == proveedor_id
    )
    if local_id is not None:
        count_query = count_query.filter(Oferta.local_id == local_id)
    if estados:
        count_query = count_query.filter(Oferta.estado.in_(estados))
    if solicitud_id is not None:
        count_query = count_query.filter(Oferta.solicitud_id == solicitud_id)
    if fecha_desde is not None:
        count_query = count_query.filter(Oferta.created_at >= fecha_desde)
    if fecha_hasta is not None:
        count_query = count_query.filter(Oferta.created_at <= fecha_hasta)

    total_count = count_query.scalar()

    return ofertas, total_count


def get_offers_by_solicitud_id(
    db: Session,
    solicitud_id: int,
) -> tuple[list[Oferta], Solicitud | None]:
    """
    Obtiene todas las ofertas activas o aceptadas de una solicitud con sus relaciones
    necesarias para el cálculo de distancia.

    Carga eager las relaciones:
    - Oferta -> Proveedor
    - Oferta -> Local -> Direcciones (para obtener coordenadas del proveedor)
    - Oferta -> Detalles

    Args:
        db: Sesión activa de SQLAlchemy
        solicitud_id: ID de la solicitud

    Returns:
        Tupla con (lista de ofertas con relaciones cargadas, solicitud)
        La solicitud contiene las coordenadas del cliente (latitud, longitud)
    """
    solicitud = db.query(Solicitud).filter(Solicitud.id == solicitud_id).first()

    if not solicitud:
        return [], None

    ofertas = (
        db.query(Oferta)
        .filter(
            Oferta.solicitud_id == solicitud_id,
            Oferta.estado.in_(ESTADOS_OFERTA_VISIBLES_EN_SOLICITUD),
        )
        .options(
            joinedload(Oferta.proveedor),
            joinedload(Oferta.local).joinedload(LocalProveedor.direcciones),
            joinedload(Oferta.detalles),
        )
        .order_by(Oferta.created_at.desc())
        .all()
    )

    return ofertas, solicitud
