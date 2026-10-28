from uuid import UUID

from sqlalchemy.orm import Session

from tdservice.app.models.Imagen import Imagen


def create_image(db: Session, image: Imagen) -> Imagen:
    db.add(image)
    db.commit()
    db.refresh(image)
    return image

def get_image_by_id(db: Session, image_id: UUID) -> Imagen | None:
    return db.query(Imagen).filter(Imagen.id == image_id).first()

def update_image(db: Session, image_id: UUID, contenido: bytes, mime_type: str) -> Imagen:
    image = get_image_by_id(db, image_id)
    image.contenido = contenido
    image.mime_type = mime_type
    db.commit()
    db.refresh(image)
    return image

def delete_image(db: Session, image_id: UUID) -> None:
    image = get_image_by_id(db, image_id)
    db.delete(image)
    db.commit()