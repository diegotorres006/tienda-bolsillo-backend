from datetime import datetime
from uuid import UUID

from sqlalchemy.orm import Session

from tdservice.app.core.exceptions import ResourceNotFoundError
from tdservice.app.models.BannerPublicidad import BannerPublicidad
from tdservice.app.repository.banner_repository import (
    create_banner,
    get_banner_by_id,
    list_active_banners,
    list_all_banners,
    set_activo,
    update_banner,
)
from tdservice.app.schemas.request.banner import (
    BannerCreateRequest,
    BannerUpdateRequest,
)
from tdservice.app.schemas.response.banner import BannerListResponse, BannerSchema
from tdservice.app.services.interfaces.banner_service import IBannerService
from tdservice.app.utils.imagen_policy import campos_imagen, desde_base64


class BannerService(IBannerService):
    def imagen(self, db: Session, banner_id: UUID) -> tuple[bytes, str]:
        banner = get_banner_by_id(db, banner_id)
        if banner is None:
            raise ResourceNotFoundError(f"Banner con ID {banner_id} no encontrado")
        return banner.contenido, banner.mime_type

    def crear(self, db: Session, data: BannerCreateRequest) -> BannerSchema:
        banner = BannerPublicidad(
            **campos_imagen(data.contenido_base64),
            titulo=data.titulo,
            orden=data.orden,
            fecha_inicio=data.fecha_inicio,
            fecha_fin=data.fecha_fin,
        )
        create_banner(db, banner)
        return BannerSchema.model_validate(banner)

    def listar(self, db: Session) -> BannerListResponse:
        banners = list_all_banners(db)
        return BannerListResponse(items=[BannerSchema.model_validate(b) for b in banners])

    def listar_activos(self, db: Session) -> list[BannerSchema]:
        banners = list_active_banners(db, datetime.now())
        return [BannerSchema.model_validate(b) for b in banners]

    def actualizar(self, db: Session, banner_id: UUID, data: BannerUpdateRequest) -> BannerSchema:
        banner = get_banner_by_id(db, banner_id)
        if banner is None:
            raise ResourceNotFoundError(f"Banner con ID {banner_id} no encontrado")

        cambios = data.model_dump(exclude_unset=True)
        # La imagen no es un campo del modelo: se guarda en binario, así que
        # un setattr genérico la escribiría en un atributo suelto sin llegar
        # nunca a la base.
        imagen_base64 = cambios.pop("contenido_base64", None)
        if imagen_base64 is not None:
            banner.contenido, banner.mime_type = desde_base64(imagen_base64)
        for field, value in cambios.items():
            setattr(banner, field, value)

        update_banner(db, banner)
        return BannerSchema.model_validate(banner)

    def deshabilitar(self, db: Session, banner_id: UUID) -> BannerSchema:
        banner = get_banner_by_id(db, banner_id)
        if banner is None:
            raise ResourceNotFoundError(f"Banner con ID {banner_id} no encontrado")
        set_activo(db, banner, False)
        return BannerSchema.model_validate(banner)

    def habilitar(self, db: Session, banner_id: UUID) -> BannerSchema:
        banner = get_banner_by_id(db, banner_id)
        if banner is None:
            raise ResourceNotFoundError(f"Banner con ID {banner_id} no encontrado")
        set_activo(db, banner, True)
        return BannerSchema.model_validate(banner)


def get_banner_service() -> IBannerService:
    return BannerService()
