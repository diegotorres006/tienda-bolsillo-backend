from fastapi import APIRouter, Depends, status
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.exceptions import BussinesException
from tdservice.app.core.security import get_current_user
from tdservice.app.models.Banco import Banco
from tdservice.app.models.enums import EstadoBancoEnum
from tdservice.app.models.Usuario import Usuario
from tdservice.app.repository import banco_repository
from tdservice.app.schemas.response.transaccion import BancoResponse

router = APIRouter(prefix="/bancos", tags=["Bancos"])


class BancoCreateRequest(BaseModel):
    nombre_banco: str = Field(..., max_length=150)
    codigo_banco: str | None = Field(None, max_length=20)


@router.get(
    "/",
    response_model=list[BancoResponse],
    summary="Listar bancos activos",
)
def get_all(
    db: Session = Depends(get_db),
):
    # Sin auth a propósito: es un catálogo de solo lectura (bancos activos),
    # no expone nada sensible, y el registro de proveedor lo necesita antes
    # de que exista sesión (mismo criterio ya usado para categorías de
    # negocio). Los endpoints de escritura siguen protegidos.
    return banco_repository.get_all(db)


@router.get(
    "/{banco_id}",
    response_model=BancoResponse,
    summary="Obtener banco por ID",
)
def get_by_id(
    banco_id: int,
    db: Session = Depends(get_db),
    _: Usuario = Depends(get_current_user),
):
    banco = banco_repository.get_by_id(db, banco_id)
    if not banco:
        raise BussinesException(detail="Banco no encontrado", status_code=status.HTTP_404_NOT_FOUND)
    return banco


@router.post(
    "/",
    response_model=BancoResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Registrar banco",
)
def create(
    data: BancoCreateRequest,
    db: Session = Depends(get_db),
    _: Usuario = Depends(get_current_user),
):
    banco = Banco(
        nombre_banco=data.nombre_banco,
        codigo_banco=data.codigo_banco,
        estado=EstadoBancoEnum.ACTIVO,
    )
    return banco_repository.save(db, banco)


@router.patch(
    "/{banco_id}",
    response_model=BancoResponse,
    summary="Actualizar banco",
)
def update(
    banco_id: int,
    data: BancoCreateRequest,
    db: Session = Depends(get_db),
    _: Usuario = Depends(get_current_user),
):
    banco = banco_repository.get_by_id(db, banco_id)
    if not banco:
        raise BussinesException(detail="Banco no encontrado", status_code=status.HTTP_404_NOT_FOUND)
    banco.nombre_banco = data.nombre_banco
    banco.codigo_banco = data.codigo_banco
    return banco_repository.update(db, banco)
