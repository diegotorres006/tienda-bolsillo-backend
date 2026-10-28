from abc import ABC, abstractmethod

from sqlalchemy.orm import Session

from tdservice.app.schemas.request.proveedor import (
    ProveedorCreateRequest,
    ProveedorUpdateRequest,
)
from tdservice.app.schemas.response.proveedor import (
    ProveedorPublicSchema,
    ProveedorSchema,
)


class IProveedorService(ABC):
    @abstractmethod
    def create_proveedor(
        self, db: Session, proveedor_data: ProveedorCreateRequest, usuario_id: int
    ) -> ProveedorSchema: ...

    @abstractmethod
    def get_my_proveedor(self, db: Session, usuario_id: int) -> ProveedorSchema: ...

    @abstractmethod
    def get_proveedor_by_id(self, db: Session, proveedor_id: int) -> ProveedorPublicSchema: ...

    @abstractmethod
    def update_proveedor(
        self,
        db: Session,
        proveedor_id: int,
        proveedor_data: ProveedorUpdateRequest,
        usuario_id: int,
    ) -> ProveedorSchema: ...

    @abstractmethod
    def delete_proveedor(self, db: Session, proveedor_id: int, usuario_id: int) -> None: ...
