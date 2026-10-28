from uuid import UUID

from sqlalchemy.orm import Session

from tdservice.app.models.Cliente import Cliente
from tdservice.app.models.Proveedor import Proveedor


def get_cliente_by_usuario_id(db: Session, usuario_id: int) -> Cliente | None:
    return db.query(Cliente).filter(Cliente.usuario_id == usuario_id).first()


def get_proveedor_by_usuario_id(db: Session, usuario_id: int) -> Proveedor | None:
    return db.query(Proveedor).filter(Proveedor.usuario_id == usuario_id).first()


def update_cliente_foto_perfil(
    db: Session, cliente_id: int, foto_perfil_id: UUID
) -> Cliente:
    cliente = db.query(Cliente).filter(Cliente.id == cliente_id).first()
    cliente.foto_perfil_id = foto_perfil_id
    db.commit()
    db.refresh(cliente)
    return cliente


def update_proveedor_foto_perfil(
    db: Session, proveedor_id: int, foto_perfil_id: UUID
) -> Proveedor:
    proveedor = db.query(Proveedor).filter(Proveedor.id == proveedor_id).first()
    proveedor.foto_perfil_id = foto_perfil_id
    db.commit()
    db.refresh(proveedor)
    return proveedor
