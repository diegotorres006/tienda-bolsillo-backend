import os
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Request, Response, status
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.security import get_current_user
from tdservice.app.models import Usuario
from tdservice.app.models.Cliente import Cliente
from tdservice.app.models.Proveedor import Proveedor
from tdservice.app.services.image_service import get_image_service
from tdservice.app.services.interfaces.image_service import IImageService
from tdservice.app.utils.imagen_response import respuesta_imagen

router = APIRouter(prefix="/images", tags=["images"])
ALLOW_SHARED_PROFILE_IMAGES = os.getenv(
    "ALLOW_SHARED_PROFILE_IMAGES", "false"
).strip().lower() in {"1", "true", "yes", "on"}


def _is_own_profile_image(db: Session, current_user: Usuario, image_id: UUID) -> bool:
    cliente = db.query(Cliente).filter(Cliente.usuario_id == current_user.id).first()
    if cliente is not None and cliente.foto_perfil_id == image_id:
        return True

    proveedor = (
        db.query(Proveedor)
        .filter(Proveedor.usuario_id == current_user.id)
        .first()
    )
    return bool(proveedor is not None and proveedor.foto_perfil_id == image_id)


@router.get(
    "/{image_id}",
    response_class=Response,
    status_code=status.HTTP_200_OK,
    summary="Obtener una imagen por ID",
    description="""
    Obtiene una imagen específica por su ID.
    
    Este endpoint retorna los bytes de la imagen, con su propio
    Content-Type y un ETag para que el cliente revalide en vez de volver a
    bajarla.

    **Autenticación:**
    - Requiere token JWT válido

    **Parámetros:**
    - image_id: UUID de la imagen a obtener

    **Respuesta:**
    - Los bytes de la imagen

    **Errores:**
    - 304: El cliente ya tiene esta versión de la imagen
    - 404: Imagen no encontrada
    - 401: No autenticado
    """,
    responses={
        200: {"description": "Imagen encontrada", "content": {"image/*": {}}},
        401: {"description": "No autenticado"},
        404: {"description": "Imagen no encontrada"},
    },)
def get_image(
    image_id: UUID,
    request: Request,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    image_service: IImageService = Depends(get_image_service),
) -> Response:
    if not ALLOW_SHARED_PROFILE_IMAGES and not _is_own_profile_image(
        db, current_user, image_id
    ):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="No autorizado para acceder a esta imagen",
        )

    return respuesta_imagen(*image_service.get_image(db, image_id), request)