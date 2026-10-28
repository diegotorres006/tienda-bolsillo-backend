from abc import ABC, abstractmethod
from uuid import UUID

from sqlalchemy.orm import Session

from tdservice.app.schemas.request.imagen import (
    ImagenCreateRequest,
    ImagenUpdateRequest,
)
from tdservice.app.schemas.response.imagen import ImagenSchema


class IImageService(ABC):
    @abstractmethod
    def create_image(self, db: Session, data: ImagenCreateRequest) -> ImagenSchema: ...

    @abstractmethod
    def get_image(self, db: Session, image_id: UUID) -> tuple[bytes, str]:
        """Bytes de la imagen y su MIME, listos para servir."""

    @abstractmethod
    def update_image(
        self, db: Session, image_id: UUID, data: ImagenUpdateRequest
    ) -> ImagenSchema: ...

    @abstractmethod
    def delete_image(self, db: Session, image_id: UUID) -> None: ...
