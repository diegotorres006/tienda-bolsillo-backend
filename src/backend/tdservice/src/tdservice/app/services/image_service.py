from uuid import UUID

from sqlalchemy.orm import Session

from tdservice.app.core.exceptions import ResourceNotFoundError
from tdservice.app.models.Imagen import Imagen
from tdservice.app.repository.image_repository import (
    create_image,
    delete_image,
    get_image_by_id,
    update_image,
)
from tdservice.app.schemas.request.imagen import (
    ImagenCreateRequest,
    ImagenUpdateRequest,
)
from tdservice.app.schemas.response.imagen import ImagenSchema
from tdservice.app.services.interfaces.image_service import IImageService
from tdservice.app.utils.imagen_policy import campos_imagen, desde_base64


class ImageService(IImageService):
    """
    Servicio de dominio genérico para operaciones CRUD sobre la entidad Imagen.

    Las imágenes llegan en base64 dentro del JSON y se guardan en binario.
    Es utilizado por ProfileService
    """

    def create_image(self, db: Session, data: ImagenCreateRequest) -> ImagenSchema:
        image = Imagen(**campos_imagen(data.contenido_base64))
        created_image = create_image(db, image)
        return ImagenSchema.model_validate(created_image)

    def get_image(self, db: Session, image_id: UUID) -> tuple[bytes, str]:
        image = get_image_by_id(db, image_id)
        if not image:
            raise ResourceNotFoundError(f"Imagen con ID {image_id} no encontrada")
        return image.contenido, image.mime_type

    def update_image(
        self, db: Session, image_id: UUID, data: ImagenUpdateRequest
    ) -> ImagenSchema:
        image = get_image_by_id(db, image_id)
        if not image:
            raise ResourceNotFoundError(f"Imagen con ID {image_id} no encontrada")

        updated_image = update_image(db, image_id, *desde_base64(data.contenido_base64))
        return ImagenSchema.model_validate(updated_image)

    def delete_image(self, db: Session, image_id: UUID) -> None:
        image = get_image_by_id(db, image_id)
        if not image:
            raise ResourceNotFoundError(f"Imagen con ID {image_id} no encontrada")

        delete_image(db, image_id)


def get_image_service() -> IImageService:
    return ImageService()
