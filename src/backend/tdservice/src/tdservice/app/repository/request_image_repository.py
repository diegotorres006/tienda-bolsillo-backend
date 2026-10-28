from uuid import UUID

from sqlalchemy.orm import Session

from tdservice.app.models.ImagenSolicitud import ImagenSolicitud


def get_imagen_solicitud_by_id(db: Session, imagen_id: UUID) -> ImagenSolicitud | None:
    """
    Obtiene una imagen de solicitud por su ID.

    Args:
        db: Sesión activa de SQLAlchemy
        imagen_id: UUID de la imagen

    Returns:
        ImagenSolicitud instance o None si no existe
    """
    return db.query(ImagenSolicitud).filter(ImagenSolicitud.id == imagen_id).first()
