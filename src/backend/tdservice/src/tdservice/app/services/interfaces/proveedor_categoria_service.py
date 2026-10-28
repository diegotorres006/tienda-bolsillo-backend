from abc import ABC, abstractmethod

from sqlalchemy.orm import Session


class IProveedorCategoriaService(ABC):
    @abstractmethod
    def list_categories(self, db: Session, proveedor_id: int): ...

    @abstractmethod
    def add_categories(self, db: Session, proveedor_id: int, categoria_ids: list[int]): ...

    @abstractmethod
    def add_categories_without_commit(
        self, db: Session, proveedor_id: int, categoria_ids: list[int]
    ) -> None: ...

    @abstractmethod
    def replace_categories(self, db: Session, proveedor_id: int, categoria_ids: list[int]): ...

    @abstractmethod
    def remove_category(self, db: Session, proveedor_id: int, categoria_id: int): ...
