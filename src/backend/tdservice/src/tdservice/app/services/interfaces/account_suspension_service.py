from abc import ABC, abstractmethod

from sqlalchemy.orm import Session

from tdservice.app.models.Usuario import Usuario


class IAccountSuspensionService(ABC):
    @abstractmethod
    def suspend_account(self, db: Session, current_user: Usuario) -> None: ...

    @abstractmethod
    def reactivate_account(self, db: Session, usuario: Usuario) -> None: ...
