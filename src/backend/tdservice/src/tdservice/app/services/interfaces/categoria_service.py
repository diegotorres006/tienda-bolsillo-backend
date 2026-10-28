from abc import ABC, abstractmethod

from sqlalchemy.orm import Session


class ICategoriaService(ABC):
    @abstractmethod
    def list_active_categories(self, db: Session): ...

    @abstractmethod
    def search_categories_by_name(self, db: Session, nombre: str): ...
