from abc import ABC, abstractmethod

from sqlalchemy.orm import Session

from tdservice.app.models.enums import RolUsuarioEnum
from tdservice.app.schemas.request.admin_usuario import (
    AdminUsuarioCreateRequest,
    AdminUsuarioRolesUpdateRequest,
)
from tdservice.app.schemas.response.usuario import (
    PaginatedUsuarioInternoResponse,
    UsuarioSchema,
)


class IAdminUsuarioService(ABC):
    @abstractmethod
    def crear(self, db: Session, data: AdminUsuarioCreateRequest) -> UsuarioSchema: ...

    @abstractmethod
    def listar(
        self, db: Session, page: int, limit: int, rol: RolUsuarioEnum | None = None
    ) -> PaginatedUsuarioInternoResponse: ...

    @abstractmethod
    def actualizar_roles(
        self, db: Session, usuario_id: int, data: AdminUsuarioRolesUpdateRequest
    ) -> UsuarioSchema: ...

    @abstractmethod
    def deshabilitar(self, db: Session, usuario_id: int) -> UsuarioSchema: ...

    @abstractmethod
    def habilitar(self, db: Session, usuario_id: int) -> UsuarioSchema: ...
