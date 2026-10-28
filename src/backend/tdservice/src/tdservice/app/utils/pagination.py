from sqlalchemy.orm import Query


def paginate(query: Query, page: int, limit: int) -> tuple[list, int]:
    """Cuenta el total de `query` y devuelve la página pedida (1-indexed).

    El `order_by`/filtros deben aplicarse a `query` antes de llamar a esta
    función; aquí solo se resuelve el conteo + offset/limit repetidos en
    todos los repositorios paginados.
    """
    total = query.count()
    items = query.offset((page - 1) * limit).limit(limit).all()
    return items, total
