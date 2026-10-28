from typing import Any

from sqlalchemy.orm import Session

from tdservice.app.models.ParametroSistema import ParametroSistema


def get_parametro(db: Session, clave: str) -> ParametroSistema | None:
    return db.query(ParametroSistema).filter(ParametroSistema.clave == clave).first()


def get_valor(db: Session, clave: str, default: Any = None) -> Any:
    """Atajo para leer solo el valor de un parametro, con fallback si no existe."""
    parametro = get_parametro(db, clave)
    return parametro.valor if parametro is not None else default


def list_parametros(db: Session) -> list[ParametroSistema]:
    return db.query(ParametroSistema).order_by(ParametroSistema.clave).all()


def upsert_parametro(
    db: Session,
    clave: str,
    valor: Any,
    descripcion: str | None,
    actualizado_por_usuario_id: int,
) -> ParametroSistema:
    parametro = get_parametro(db, clave)
    if parametro is None:
        parametro = ParametroSistema(clave=clave, valor=valor)
        db.add(parametro)
    else:
        parametro.valor = valor

    if descripcion is not None:
        parametro.descripcion = descripcion
    parametro.actualizado_por_usuario_id = actualizado_por_usuario_id

    db.commit()
    db.refresh(parametro)
    return parametro
