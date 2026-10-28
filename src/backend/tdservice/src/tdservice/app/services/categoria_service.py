from sqlalchemy.orm import Session

from tdservice.app.repository.categoria_repository import (
    get_all_active_categories,
    search_active_categories_by_name,
)
from tdservice.app.services.interfaces.categoria_service import ICategoriaService


class CategoriaService(ICategoriaService):
    def list_active_categories(self, db: Session):
        return get_all_active_categories(db)

    def search_categories_by_name(self, db: Session, nombre: str):
        return search_active_categories_by_name(db, nombre)


def get_categoria_service() -> ICategoriaService:
    return CategoriaService()
