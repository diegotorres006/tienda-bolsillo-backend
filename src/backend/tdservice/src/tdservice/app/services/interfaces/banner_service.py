from abc import ABC, abstractmethod
from uuid import UUID

from sqlalchemy.orm import Session

from tdservice.app.schemas.request.banner import (
    BannerCreateRequest,
    BannerUpdateRequest,
)
from tdservice.app.schemas.response.banner import BannerListResponse, BannerSchema


class IBannerService(ABC):
    @abstractmethod
    def imagen(self, db: Session, banner_id: UUID) -> tuple[bytes, str]:
        """Bytes del banner y su MIME, listos para servir."""

    @abstractmethod
    def crear(self, db: Session, data: BannerCreateRequest) -> BannerSchema: ...

    @abstractmethod
    def listar(self, db: Session) -> BannerListResponse: ...

    @abstractmethod
    def listar_activos(self, db: Session) -> list[BannerSchema]: ...

    @abstractmethod
    def actualizar(self, db: Session, banner_id: UUID, data: BannerUpdateRequest) -> BannerSchema: ...

    @abstractmethod
    def deshabilitar(self, db: Session, banner_id: UUID) -> BannerSchema: ...

    @abstractmethod
    def habilitar(self, db: Session, banner_id: UUID) -> BannerSchema: ...
