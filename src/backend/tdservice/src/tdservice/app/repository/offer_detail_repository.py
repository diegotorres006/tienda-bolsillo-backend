from sqlalchemy.orm import Session

from tdservice.app.models.Oferta import DetalleOferta


def create_offer_detail(db: Session, detail: DetalleOferta, commit: bool = True) -> DetalleOferta:
    db.add(detail)
    if commit:
        db.commit()
        db.refresh(detail)
    else:
        db.flush()
    return detail

