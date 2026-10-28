from sqlalchemy.orm import Session, selectinload

from tdservice.app.models import ClienteDireccion


def create_client_address(db: Session, address: ClienteDireccion) -> ClienteDireccion:
    db.add(address)
    db.commit()
    db.refresh(address)
    return address


def get_client_address_by_id(
    db: Session,
    cliente_id: int,
    address_id: int,
) -> ClienteDireccion | None:
    return (
        db.query(ClienteDireccion)
        .options(
            selectinload(ClienteDireccion.provincia),
            selectinload(ClienteDireccion.canton),
            selectinload(ClienteDireccion.parroquia),
        )
        .filter(
            ClienteDireccion.id == address_id,
            ClienteDireccion.cliente_id == cliente_id,
        )
        .first()
    )


def get_client_addresses(
    db: Session,
    cliente_id: int,
) -> list[ClienteDireccion]:
    return (
        db.query(ClienteDireccion)
        .options(
            selectinload(ClienteDireccion.provincia),
            selectinload(ClienteDireccion.canton),
            selectinload(ClienteDireccion.parroquia),
        )
        .filter(ClienteDireccion.cliente_id == cliente_id)
        .order_by(ClienteDireccion.es_principal.desc(), ClienteDireccion.created_at.desc())
        .all()
    )


def update_client_address(db: Session, address: ClienteDireccion) -> ClienteDireccion:
    db.add(address)
    db.commit()
    db.refresh(address)
    return address


def delete_client_address(db: Session, address: ClienteDireccion) -> None:
    db.delete(address)
    db.commit()


def clear_other_primary_addresses(
    db: Session,
    cliente_id: int,
    exclude_id: int | None = None,
) -> None:
    query = db.query(ClienteDireccion).filter(
        ClienteDireccion.cliente_id == cliente_id,
        ClienteDireccion.es_principal.is_(True),
    )
    if exclude_id is not None:
        query = query.filter(ClienteDireccion.id != exclude_id)

    for addr in query.all():
        addr.es_principal = False


def get_total_client_addresses(db: Session, cliente_id: int) -> int:
    return (
        db.query(ClienteDireccion)
        .filter(ClienteDireccion.cliente_id == cliente_id)
        .count()
    )
