from fastapi import APIRouter, Depends, status
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.security import get_current_user
from tdservice.app.models import Usuario
from tdservice.app.schemas.request.favorito import FavoritoTransaccionCreateRequest
from tdservice.app.schemas.response.favorito import FavoritoSchema
from tdservice.app.services.favorito_service import get_favorito_service
from tdservice.app.services.interfaces.favorito_service import IFavoritoService

router = APIRouter(prefix="/favoritos", tags=["favoritos"])


@router.post(
    "/transaccion",
    response_model=FavoritoSchema,
    status_code=status.HTTP_201_CREATED,
    summary="Marcar como favorito al proveedor de una transacción",
    description="""
    Marca como favorito, para el cliente autenticado, al proveedor con el
    que cerró la transacción indicada.

    **Requiere autenticación JWT.**

    Reglas del flujo:
    - Solo el cliente de la transacción puede marcar el favorito
    - Es idempotente: si ya era favorito, devuelve el registro existente
    """,
)
def add_favorito_from_transaccion(
    favorito_data: FavoritoTransaccionCreateRequest,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    favorito_service: IFavoritoService = Depends(get_favorito_service),
) -> FavoritoSchema:
    """Crea (o reutiliza) el favorito cliente-proveedor a partir de una transacción."""

    return favorito_service.add_favorito_from_transaccion(db, favorito_data, current_user)
