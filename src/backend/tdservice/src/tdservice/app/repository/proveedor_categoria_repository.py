from sqlalchemy.orm import Session, joinedload

from tdservice.app.models import Categoria, ProveedorCategoria


def get_active_categories_by_ids(db: Session, categoria_ids: list[int]) -> list[Categoria]:
    if not categoria_ids:
        return []

    unique_ids = list(dict.fromkeys(categoria_ids))
    return (
        db.query(Categoria)
        .options(joinedload(Categoria.sector))
        .filter(Categoria.id.in_(unique_ids), Categoria.estado == "ACTIVO")
        .all()
    )


def get_provider_categories(db: Session, proveedor_id: int) -> list[Categoria]:
    return (
        db.query(Categoria)
        .options(joinedload(Categoria.sector))
        .join(ProveedorCategoria, ProveedorCategoria.categoria_id == Categoria.id)
        .filter(ProveedorCategoria.proveedor_id == proveedor_id)
        .order_by(Categoria.nombre.asc())
        .all()
    )


def add_provider_categories(
    db: Session,
    proveedor_id: int,
    categoria_ids: list[int],
    *,
    commit: bool = True,
) -> None:
    existing_ids = {
        row[0]
        for row in (
            db.query(ProveedorCategoria.categoria_id)
            .filter(ProveedorCategoria.proveedor_id == proveedor_id)
            .all()
        )
    }

    for categoria_id in categoria_ids:
        if categoria_id in existing_ids:
            continue
        db.add(ProveedorCategoria(proveedor_id=proveedor_id, categoria_id=categoria_id))

    if commit:
        db.commit()


def replace_provider_categories(
    db: Session,
    proveedor_id: int,
    categoria_ids: list[int],
    *,
    commit: bool = True,
) -> None:
    (
        db.query(ProveedorCategoria)
        .filter(ProveedorCategoria.proveedor_id == proveedor_id)
        .delete(synchronize_session=False)
    )

    for categoria_id in categoria_ids:
        db.add(ProveedorCategoria(proveedor_id=proveedor_id, categoria_id=categoria_id))

    if commit:
        db.commit()


def remove_provider_category(db: Session, proveedor_id: int, categoria_id: int) -> bool:
    deleted = (
        db.query(ProveedorCategoria)
        .filter(
            ProveedorCategoria.proveedor_id == proveedor_id,
            ProveedorCategoria.categoria_id == categoria_id,
        )
        .delete(synchronize_session=False)
    )
    if deleted:
        db.commit()
        return True
    db.rollback()
    return False
