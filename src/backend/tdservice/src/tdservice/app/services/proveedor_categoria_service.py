from fastapi import HTTPException, status
from sqlalchemy.orm import Session

from tdservice.app.repository.proveedor_categoria_repository import (
    add_provider_categories,
    get_active_categories_by_ids,
    get_provider_categories,
    remove_provider_category,
    replace_provider_categories,
)
from tdservice.app.services.interfaces.proveedor_categoria_service import (
    IProveedorCategoriaService,
)


class ProveedorCategoriaService(IProveedorCategoriaService):
    def list_categories(self, db: Session, proveedor_id: int):
        return get_provider_categories(db, proveedor_id)

    def _validate_active_categories_exist(self, db: Session, categoria_ids: list[int]) -> list[int]:
        categorias = get_active_categories_by_ids(db, categoria_ids)
        found_ids = {categoria.id for categoria in categorias}
        requested_ids = set(categoria_ids)
        missing = requested_ids - found_ids
        if missing:
            missing_list = ", ".join(str(x) for x in sorted(missing))
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Categorias no encontradas o inactivas: {missing_list}",
            )
        return list(dict.fromkeys(categoria_ids))

    def add_categories(self, db: Session, proveedor_id: int, categoria_ids: list[int]):
        valid_ids = self._validate_active_categories_exist(db, categoria_ids)
        add_provider_categories(db, proveedor_id, valid_ids)
        return get_provider_categories(db, proveedor_id)

    def add_categories_without_commit(self, db: Session, proveedor_id: int, categoria_ids: list[int]) -> None:
        valid_ids = self._validate_active_categories_exist(db, categoria_ids)
        add_provider_categories(db, proveedor_id, valid_ids, commit=False)

    def replace_categories(self, db: Session, proveedor_id: int, categoria_ids: list[int]):
        valid_ids = self._validate_active_categories_exist(db, categoria_ids)
        replace_provider_categories(db, proveedor_id, valid_ids)
        return get_provider_categories(db, proveedor_id)

    def remove_category(self, db: Session, proveedor_id: int, categoria_id: int):
        removed = remove_provider_category(db, proveedor_id, categoria_id)
        if not removed:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="La categoria no esta asociada al proveedor",
            )
        return get_provider_categories(db, proveedor_id)


def get_proveedor_categoria_service() -> IProveedorCategoriaService:
    return ProveedorCategoriaService()
