from sqlalchemy.orm import Session, joinedload

from tdservice.app.models import Categoria


def get_all_active_categories(db: Session) -> list[Categoria]:
    return (
        db.query(Categoria)
        .options(joinedload(Categoria.sector))
        .filter(Categoria.estado == "ACTIVO")
        .order_by(Categoria.orden.asc(), Categoria.nombre.asc())
        .all()
    )


def search_active_categories_by_name(db: Session, name_query: str) -> list[Categoria]:
    search_term = (name_query or "").strip()
    if not search_term:
        return []

    return (
        db.query(Categoria)
        .options(joinedload(Categoria.sector))
        .filter(
            Categoria.estado == "ACTIVO",
            Categoria.nombre.ilike(f"%{search_term}%"),
        )
        .order_by(Categoria.orden.asc(), Categoria.nombre.asc())
        .all()
    )
