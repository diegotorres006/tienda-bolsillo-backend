from abc import ABC, abstractmethod

from sqlalchemy.orm import Session

from tdservice.app.models.Usuario import Usuario
from tdservice.app.schemas.request.imagen import (
    ImagenCreateRequest,
    ImagenUpdateRequest,
)
from tdservice.app.schemas.response.imagen import ImagenIdSchema


class IProfileService(ABC):
    @abstractmethod
    def create_client_profile_image(
        self, db: Session, user: Usuario, data: ImagenCreateRequest
    ) -> ImagenIdSchema: ...

    @abstractmethod
    def update_client_profile_image(
        self, db: Session, user: Usuario, data: ImagenUpdateRequest
    ) -> ImagenIdSchema: ...

    @abstractmethod
    def create_provider_profile_image(
        self, db: Session, user: Usuario, data: ImagenCreateRequest
    ) -> ImagenIdSchema: ...

    @abstractmethod
    def update_provider_profile_image(
        self, db: Session, user: Usuario, data: ImagenUpdateRequest
    ) -> ImagenIdSchema: ...
