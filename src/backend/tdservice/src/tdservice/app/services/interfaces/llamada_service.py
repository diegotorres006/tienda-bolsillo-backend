from abc import ABC, abstractmethod

from sqlalchemy.orm import Session

from tdservice.app.models.Cliente import Cliente
from tdservice.app.models.Llamada import Llamada
from tdservice.app.models.Proveedor import Proveedor


class ILlamadaService(ABC):
    @abstractmethod
    def initiate_call(
        self,
        db: Session,
        cliente: Cliente,
        proveedor_usuario_id: int,
        conversacion_id: int | None = None,
    ) -> Llamada: ...

    @abstractmethod
    def accept_call(
        self, db: Session, proveedor: Proveedor, call_id: str, dispositivo_id: int
    ) -> dict: ...

    @abstractmethod
    def get_client_token(self, db: Session, cliente: Cliente, call_id: str) -> dict: ...

    @abstractmethod
    def reject_call(
        self, db: Session, proveedor: Proveedor, call_id: str
    ) -> tuple[int, int] | None: ...

    @abstractmethod
    def end_call(
        self, db: Session, usuario_id: int, call_id: str
    ) -> tuple[int, int] | None: ...

    @abstractmethod
    async def timeout_watcher(self, call_id_str: str) -> None: ...

    @abstractmethod
    def get_status(self, db: Session, call_id: str) -> Llamada | None: ...

    @abstractmethod
    def get_session_state(self, db: Session, call_id_str: str) -> dict: ...

    @abstractmethod
    def get_elapsed_seconds(self, db: Session, call_id_str: str) -> int | None: ...

    @abstractmethod
    def renew_agora_token(self, db: Session, call_id_str: str, user_id: int) -> str | None: ...

    @abstractmethod
    async def handle_participant_disconnect(
        self, call_id_str: str, user_id: int, db_factory
    ) -> None: ...

    @abstractmethod
    async def sweep_orphaned_calls(self, db: Session) -> int: ...
