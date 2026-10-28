"""
Endpoints de banners de publicidad.

Gestión (crear/listar todos/actualizar/deshabilitar/habilitar) protegida con
la matriz de permisos CLAD centralizada en `tdservice.app.core.permissions`
(recurso "banners_publicidad", rol típico ADMIN_PLATAFORMA).

`GET /banners/active` es de solo lectura para cualquier usuario autenticado:
lo consume la app del proveedor para mostrar el banner en su Home.
"""

from uuid import UUID

from fastapi import APIRouter, Depends, Request, Response, status
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.permissions import AccionCLAD
from tdservice.app.core.security import get_current_user, require_permission
from tdservice.app.models.Usuario import Usuario
from tdservice.app.schemas.request.banner import (
    BannerCreateRequest,
    BannerUpdateRequest,
)
from tdservice.app.schemas.response.banner import BannerListResponse, BannerSchema
from tdservice.app.services.banner_service import get_banner_service
from tdservice.app.services.interfaces.banner_service import IBannerService
from tdservice.app.utils.imagen_response import respuesta_imagen

router = APIRouter(prefix="/banners", tags=["Banners de Publicidad"])


@router.post(
    "",
    response_model=BannerSchema,
    status_code=status.HTTP_201_CREATED,
    summary="Crear un banner de publicidad",
)
def crear_banner(
    data: BannerCreateRequest,
    db: Session = Depends(get_db),
    _: Usuario = Depends(require_permission("banners_publicidad", AccionCLAD.CREAR)),
    banner_service: IBannerService = Depends(get_banner_service),
) -> BannerSchema:
    return banner_service.crear(db, data)


@router.get(
    "/active",
    response_model=list[BannerSchema],
    summary="Listar banners activos y vigentes",
    description="Cualquier usuario autenticado puede consultar los banners activos.",
)
def listar_banners_activos(
    db: Session = Depends(get_db),
    _: Usuario = Depends(get_current_user),
    banner_service: IBannerService = Depends(get_banner_service),
) -> list[BannerSchema]:
    return banner_service.listar_activos(db)


@router.get(
    "",
    response_model=BannerListResponse,
    summary="Listar todos los banners (incluye inactivos)",
)
def listar_banners(
    db: Session = Depends(get_db),
    _: Usuario = Depends(require_permission("banners_publicidad", AccionCLAD.LISTAR)),
    banner_service: IBannerService = Depends(get_banner_service),
) -> BannerListResponse:
    return banner_service.listar(db)


@router.put(
    "/{banner_id}",
    response_model=BannerSchema,
    summary="Actualizar un banner de publicidad",
)
def actualizar_banner(
    banner_id: UUID,
    data: BannerUpdateRequest,
    db: Session = Depends(get_db),
    _: Usuario = Depends(require_permission("banners_publicidad", AccionCLAD.ACTUALIZAR)),
    banner_service: IBannerService = Depends(get_banner_service),
) -> BannerSchema:
    return banner_service.actualizar(db, banner_id, data)


@router.post(
    "/{banner_id}/deshabilitar",
    response_model=BannerSchema,
    summary="Deshabilitar un banner de publicidad",
)
def deshabilitar_banner(
    banner_id: UUID,
    db: Session = Depends(get_db),
    _: Usuario = Depends(require_permission("banners_publicidad", AccionCLAD.DESHABILITAR)),
    banner_service: IBannerService = Depends(get_banner_service),
) -> BannerSchema:
    return banner_service.deshabilitar(db, banner_id)


@router.post(
    "/{banner_id}/habilitar",
    response_model=BannerSchema,
    summary="Rehabilitar un banner de publicidad previamente deshabilitado",
)
def habilitar_banner(
    banner_id: UUID,
    db: Session = Depends(get_db),
    _: Usuario = Depends(require_permission("banners_publicidad", AccionCLAD.ACTUALIZAR)),
    banner_service: IBannerService = Depends(get_banner_service),
) -> BannerSchema:
    return banner_service.habilitar(db, banner_id)


@router.get(
    "/{banner_id}/imagen",
    response_class=Response,
    summary="Obtener la imagen de un banner",
    description=(
        "Los bytes del banner, con su propio Content-Type y un ETag. El "
        "listado devuelve solo los metadatos: incrustar la imagen en el JSON "
        "obligaba a bajar todos los banners enteros para pintar uno."
    ),
    responses={
        200: {"description": "Banner encontrado", "content": {"image/*": {}}},
        304: {"description": "El cliente ya tiene esta versión del banner"},
    },
)
def imagen_banner(
    banner_id: UUID,
    request: Request,
    db: Session = Depends(get_db),
    _: Usuario = Depends(get_current_user),
    banner_service: IBannerService = Depends(get_banner_service),
) -> Response:
    return respuesta_imagen(*banner_service.imagen(db, banner_id), request)
