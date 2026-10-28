from abc import ABC, abstractmethod

from sqlalchemy.orm import Session

from tdservice.app.models.Notificacion import Notificacion


class INotificacionService(ABC):
    @abstractmethod
    def save(
        self,
        db: Session,
        usuario_id: int,
        title: str,
        body: str,
        notif_type: str,
        data: dict | None = None,
        target_route: str | None = None,
        es_finalizada: bool = False,
    ) -> Notificacion: ...

    @abstractmethod
    def save_safe(
        self,
        usuario_id: int,
        title: str,
        body: str,
        notif_type: str,
        data: dict | None = None,
        target_route: str | None = None,
        es_finalizada: bool = False,
    ) -> None: ...

    @abstractmethod
    def marcar_finalizadas_por_oferta(self, oferta_id: int) -> None: ...

    @abstractmethod
    def count_unread(self, db: Session, usuario_id: int) -> int: ...

    @abstractmethod
    def list_for_user(
        self,
        db: Session,
        usuario_id: int,
        page: int = 1,
        limit: int = 20,
        unread_only: bool = False,
        types: list[str] | None = None,
        excluir_finalizadas: bool = False,
    ) -> tuple[list[Notificacion], int, int]: ...

    @abstractmethod
    def mark_read(self, db: Session, notificacion_id: int, usuario_id: int) -> bool: ...

    @abstractmethod
    def mark_all_read(self, db: Session, usuario_id: int) -> int: ...

    @abstractmethod
    def delete_old(self, db: Session, dias: int = 14, segundos_test: int | None = None) -> int: ...
