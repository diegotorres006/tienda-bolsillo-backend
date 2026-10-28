from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.schemas.response.categoria import CategoriaResponse
from tdservice.app.services.categoria_service import get_categoria_service
from tdservice.app.services.interfaces.categoria_service import ICategoriaService

router = APIRouter(prefix="/categorias", tags=["categorias"])


@router.get(
    "",
    response_model=list[CategoriaResponse],
    summary="Listar categorias activas",
    description="Retorna todas las categorias activas ordenadas por nombre.",
)
def list_categories(
    db: Session = Depends(get_db),
    categoria_service: ICategoriaService = Depends(get_categoria_service),
) -> list[CategoriaResponse]:
    return categoria_service.list_active_categories(db)


@router.get(
    "/search",
    response_model=list[CategoriaResponse],
    summary="Buscar categorias por nombre",
    description="Busca categorias activas por coincidencia parcial en el nombre.",
)
def search_categories(
    nombre: str = Query(..., min_length=1, description="Texto para buscar por nombre"),
    db: Session = Depends(get_db),
    categoria_service: ICategoriaService = Depends(get_categoria_service),
) -> list[CategoriaResponse]:
    return categoria_service.search_categories_by_name(db, nombre)
