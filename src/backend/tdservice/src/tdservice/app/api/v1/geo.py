from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.models.Direccion import Canton, Parroquia, Provincia
from tdservice.app.models.enums import EstadoCatalogoGeograficoEnum

router = APIRouter(prefix="/ubicaciones", tags=["ubicaciones"])


@router.get("/provincias", summary="Listar provincias activas")
def list_provincias(db: Session = Depends(get_db)) -> list[dict]:
    rows = (
        db.query(Provincia)
        .filter(Provincia.estado == EstadoCatalogoGeograficoEnum.ACTIVO)
        .order_by(Provincia.nombre)
        .all()
    )
    return [{"id": r.id, "nombre": r.nombre} for r in rows]


@router.get("/cantones", summary="Listar todos los cantones activos")
def list_all_cantones(db: Session = Depends(get_db)) -> list[dict]:
    rows = (
        db.query(Canton)
        .filter(Canton.estado == EstadoCatalogoGeograficoEnum.ACTIVO)
        .order_by(Canton.nombre)
        .all()
    )
    return [{"id": r.id, "nombre": r.nombre} for r in rows]


@router.get("/provincias/{provincia_id}/cantones", summary="Listar cantones de una provincia")
def list_cantones(provincia_id: int, db: Session = Depends(get_db)) -> list[dict]:
    rows = (
        db.query(Canton)
        .filter(Canton.provincia_id == provincia_id, Canton.estado == EstadoCatalogoGeograficoEnum.ACTIVO)
        .order_by(Canton.nombre)
        .all()
    )
    return [{"id": r.id, "nombre": r.nombre} for r in rows]


@router.get("/cantones/{canton_id}/parroquias", summary="Listar parroquias de un canton")
def list_parroquias(canton_id: int, db: Session = Depends(get_db)) -> list[dict]:
    rows = (
        db.query(Parroquia)
        .filter(Parroquia.canton_id == canton_id, Parroquia.estado == EstadoCatalogoGeograficoEnum.ACTIVO)
        .order_by(Parroquia.nombre)
        .all()
    )
    return [{"id": r.id, "nombre": r.nombre} for r in rows]
