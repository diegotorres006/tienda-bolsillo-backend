from datetime import datetime
from uuid import UUID

from sqlalchemy import or_
from sqlalchemy.orm import Session

from tdservice.app.models.BannerPublicidad import BannerPublicidad


def create_banner(db: Session, banner: BannerPublicidad, commit: bool = True) -> BannerPublicidad:
    db.add(banner)
    if commit:
        db.commit()
        db.refresh(banner)
    else:
        db.flush()
    return banner


def get_banner_by_id(db: Session, banner_id: UUID) -> BannerPublicidad | None:
    return db.query(BannerPublicidad).filter(BannerPublicidad.id == banner_id).first()


def update_banner(db: Session, banner: BannerPublicidad, commit: bool = True) -> BannerPublicidad:
    if commit:
        db.commit()
        db.refresh(banner)
    else:
        db.flush()
    return banner


def list_all_banners(db: Session) -> list[BannerPublicidad]:
    return (
        db.query(BannerPublicidad)
        .order_by(BannerPublicidad.orden.asc(), BannerPublicidad.created_at.desc())
        .all()
    )


def list_active_banners(db: Session, now: datetime) -> list[BannerPublicidad]:
    return (
        db.query(BannerPublicidad)
        .filter(BannerPublicidad.activo.is_(True))
        .filter(or_(BannerPublicidad.fecha_inicio.is_(None), BannerPublicidad.fecha_inicio <= now))
        .filter(or_(BannerPublicidad.fecha_fin.is_(None), BannerPublicidad.fecha_fin >= now))
        .order_by(BannerPublicidad.orden.asc(), BannerPublicidad.created_at.desc())
        .all()
    )


def set_activo(db: Session, banner: BannerPublicidad, activo: bool) -> BannerPublicidad:
    banner.activo = activo
    db.commit()
    db.refresh(banner)
    return banner
