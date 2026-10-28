from uuid import UUID

from sqlalchemy.orm import Session

from tdservice.app.models.ImagenOferta import ImagenOferta


def get_offer_image_by_id(db: Session, image_id: UUID) -> ImagenOferta | None:
    return db.query(ImagenOferta).filter(ImagenOferta.id == image_id).first()
