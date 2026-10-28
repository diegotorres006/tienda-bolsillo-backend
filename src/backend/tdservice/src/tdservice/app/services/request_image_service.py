from uuid import UUID

from sqlalchemy.orm import Session

from tdservice.app.core.exceptions import ResourceNotFoundError
from tdservice.app.models import ImagenSolicitud, Solicitud
from tdservice.app.repository.request_image_repository import get_imagen_solicitud_by_id
from tdservice.app.services.interfaces.request_image_service import IRequestImageService


class RequestImageService(IRequestImageService):
    """Servicio para manejar imágenes de solicitudes."""

    def get_request_image(self, db: Session, imagen_id: UUID) -> tuple[bytes, str]:
        """
        Obtiene los bytes de una imagen de solicitud por su ID.

        Args:
            db: Sesión de base de datos
            imagen_id: UUID de la imagen

        Returns:
            Tupla (contenido, mime_type) lista para servir en binario

        Raises:
            ResourceNotFoundError: Si la imagen no existe
        """
        imagen = get_imagen_solicitud_by_id(db, imagen_id)
        if not imagen:
            raise ResourceNotFoundError(f"Imagen de solicitud con ID {imagen_id} no encontrada")

        return imagen.contenido, imagen.mime_type

    def get_solicitud_by_imagen_id(self, db: Session, imagen_id: UUID) -> Solicitud | None:
        """
        Obtiene la solicitud asociada a una imagen.

        Se resuelve por `imagenes_solicitudes.solicitud_id` y no por
        `solicitudes.imagen_id`: esa columna es solo la portada, así que
        buscar por ahí dejaba al cliente dueño del pedido sin poder ver
        ninguna foto salvo la primera.

        Args:
            db: Sesión de base de datos
            imagen_id: UUID de la imagen

        Returns:
            Solicitud asociada o None si no existe
        """
        return (
            db.query(Solicitud)
            .join(ImagenSolicitud, ImagenSolicitud.solicitud_id == Solicitud.id)
            .filter(ImagenSolicitud.id == imagen_id)
            .first()
        )


def get_request_image_service() -> IRequestImageService:
    return RequestImageService()
