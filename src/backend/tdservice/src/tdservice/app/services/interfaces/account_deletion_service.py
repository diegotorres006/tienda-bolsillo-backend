from abc import ABC, abstractmethod

from sqlalchemy.orm import Session

from tdservice.app.models.Usuario import Usuario


class IAccountDeletionService(ABC):
    @abstractmethod
    def delete_account(self, db: Session, current_user: Usuario) -> None: ...
