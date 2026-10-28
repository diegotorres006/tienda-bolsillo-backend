from abc import ABC, abstractmethod

from sqlalchemy.orm import Session

from tdservice.app.models.InvitacionLocal import InvitacionLocal
from tdservice.app.models.Proveedor import LocalProveedor
from tdservice.app.models.Usuario import Usuario
from tdservice.app.schemas.response.store_member import (
    StoreMemberResetPasswordResponse,
    StoreMemberStatusSchema,
)


class IStoreMemberService(ABC):
    @abstractmethod
    def get_status(self, db: Session, local: LocalProveedor) -> StoreMemberStatusSchema: ...

    @abstractmethod
    def invite_member(
        self, db: Session, local: LocalProveedor, email: str, invited_by: Usuario
    ) -> InvitacionLocal: ...

    @abstractmethod
    def activate_member(
        self,
        db: Session,
        token: str,
        password: str,
        acepta_terminos: bool,
        acepta_uso_datos: bool,
    ) -> Usuario: ...

    @abstractmethod
    def revoke_member(self, db: Session, local: LocalProveedor) -> None: ...

    @abstractmethod
    def reset_member_password(
        self, db: Session, local: LocalProveedor
    ) -> StoreMemberResetPasswordResponse: ...
