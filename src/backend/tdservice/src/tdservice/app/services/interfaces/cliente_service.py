from abc import ABC, abstractmethod

from sqlalchemy.orm import Session

from tdservice.app.schemas.response.cliente import (
    ClientePublicSchema,
    ClienteSchema,
)


class IClienteService(ABC):
    @abstractmethod
    def get_my_cliente(self, db: Session, usuario_id: int) -> ClienteSchema: ...

    @abstractmethod
    def get_cliente_by_id(self, db: Session, cliente_id: int) -> ClientePublicSchema: ...
