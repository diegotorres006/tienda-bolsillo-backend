
from sqlalchemy.orm import Session

from tdservice.app.models.Favorito import ProveedorFavorito


def get_favorito(
    db: Session, cliente_id: int, proveedor_id: int
) -> ProveedorFavorito | None:
    """Obtiene el favorito de un cliente hacia un proveedor, si existe."""

    return (
        db.query(ProveedorFavorito)
        .filter(
            ProveedorFavorito.cliente_id == cliente_id,
            ProveedorFavorito.proveedor_id == proveedor_id,
        )
        .first()
    )


def create_favorito(
    db: Session, favorito: ProveedorFavorito, commit: bool = True
) -> ProveedorFavorito:
    """Crea un nuevo favorito cliente-proveedor."""

    db.add(favorito)
    if commit:
        db.commit()
        db.refresh(favorito)
    else:
        db.flush()
    return favorito
