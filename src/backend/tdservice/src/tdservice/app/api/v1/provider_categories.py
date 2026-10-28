from fastapi import APIRouter, Depends, status
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.security import get_current_user, get_provider
from tdservice.app.models import Usuario
from tdservice.app.schemas.request.proveedor_categoria import (
    ProveedorCategoriasUpsertRequest,
)
from tdservice.app.schemas.response.categoria import CategoriaResponse
from tdservice.app.services.interfaces.proveedor_categoria_service import (
    IProveedorCategoriaService,
)
from tdservice.app.services.proveedor_categoria_service import (
    get_proveedor_categoria_service,
)

router = APIRouter(prefix="/providers/me/categories", tags=["provider-categories"])


@router.get(
    "",
    response_model=list[CategoriaResponse],
    summary="Listar categorias de un proveedor",
)
def list_my_categories(
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    proveedor_categoria_service: IProveedorCategoriaService = Depends(get_proveedor_categoria_service),
) -> list[CategoriaResponse]:
    proveedor = get_provider(db, current_user)
    return proveedor_categoria_service.list_categories(db, proveedor.id)


@router.post(
    "",
    response_model=list[CategoriaResponse],
    status_code=status.HTTP_201_CREATED,
    summary="Asociar categorias a un proveedor",
)
def add_my_categories(
    payload: ProveedorCategoriasUpsertRequest,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    proveedor_categoria_service: IProveedorCategoriaService = Depends(get_proveedor_categoria_service),
) -> list[CategoriaResponse]:
    proveedor = get_provider(db, current_user)
    return proveedor_categoria_service.add_categories(db, proveedor.id, payload.categoria_ids)


@router.put(
    "",
    response_model=list[CategoriaResponse],
    summary="Reemplazar categorias de un proveedor",
)
def replace_my_categories(
    payload: ProveedorCategoriasUpsertRequest,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    proveedor_categoria_service: IProveedorCategoriaService = Depends(get_proveedor_categoria_service),
) -> list[CategoriaResponse]:
    proveedor = get_provider(db, current_user)
    return proveedor_categoria_service.replace_categories(db, proveedor.id, payload.categoria_ids)


@router.delete(
    "/{categoria_id}",
    response_model=list[CategoriaResponse],
    summary="Eliminar una categoria asociada a un proveedor",
)
def delete_my_category(
    categoria_id: int,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    proveedor_categoria_service: IProveedorCategoriaService = Depends(get_proveedor_categoria_service),
) -> list[CategoriaResponse]:
    proveedor = get_provider(db, current_user)
    return proveedor_categoria_service.remove_category(db, proveedor.id, categoria_id)
