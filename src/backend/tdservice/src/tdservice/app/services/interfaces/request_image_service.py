from abc import ABC, abstractmethod
from uuid import UUID

from sqlalchemy.orm import Session

from tdservice.app.models import Solicitud


class IRequestImageService(ABC):
    @abstractmethod
    def get_request_image(self, db: Session, imagen_id: UUID) -> tuple[bytes, str]:
        """Bytes de la imagen y su MIME, listos para servir."""

    @abstractmethod
    def get_solicitud_by_imagen_id(self, db: Session, imagen_id: UUID) -> Solicitud | None: ...
