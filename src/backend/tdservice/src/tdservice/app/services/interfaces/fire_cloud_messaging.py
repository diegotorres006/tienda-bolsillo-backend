from abc import ABC, abstractmethod
from uuid import UUID

from sqlalchemy.orm import Session

from tdservice.app.models.Usuario import Usuario


class IFireCloudMessagingService(ABC):
    @abstractmethod
    def register_device(
        self,
        db: Session,
        user: Usuario,
        fcm_token: str,
        platform: str,
        device_id: UUID | None = None,
    ) -> dict: ...

    @abstractmethod
    def unregister_device(
        self,
        db: Session,
        user: Usuario,
        fcm_token: str,
        device_id: UUID | None = None,
    ) -> dict: ...

    @abstractmethod
    def desactivar_cuenta_dispositivo(
        self, db: Session, usuario_id: int, device_id: UUID
    ) -> dict: ...

    @abstractmethod
    def update_user_fcm_token(
        self, db: Session, user: Usuario, fcm_token: str, platform: str
    ) -> dict: ...

    @abstractmethod
    def clear_user_token(self, db: Session, user: Usuario) -> dict: ...
