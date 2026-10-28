import math

from sqlalchemy.orm import Session

from tdservice.app.core.exceptions import EmailAlreadyExistsError, ResourceNotFoundError
from tdservice.app.models.enums import EstadoUsuarioEnum, RolUsuarioEnum
from tdservice.app.repository import admin_usuario_repository
from tdservice.app.repository.refresh_token_repository import revoke_all_user_tokens
from tdservice.app.schemas.request.admin_usuario import (
    AdminUsuarioCreateRequest,
    AdminUsuarioRolesUpdateRequest,
)
from tdservice.app.schemas.response.usuario import (
    PaginatedUsuarioInternoResponse,
    UsuarioSchema,
)
from tdservice.app.services.interfaces.admin_usuario_service import IAdminUsuarioService
from tdservice.app.utils.password import hash_password


class AdminUsuarioService(IAdminUsuarioService):
    """Orquesta el CLAD de usuarios internos (staff administrativo)."""

    def crear(self, db: Session, data: AdminUsuarioCreateRequest) -> UsuarioSchema:
        if admin_usuario_repository.get_by_email(db, data.email):
            raise EmailAlreadyExistsError(
                f"Ya existe un usuario con el email {data.email}"
            )

        usuario = admin_usuario_repository.create_usuario_interno(
            db, data.email, hash_password(data.password), data.roles
        )
        return UsuarioSchema.model_validate(usuario)

    def listar(
        self, db: Session, page: int, limit: int, rol: RolUsuarioEnum | None = None
    ) -> PaginatedUsuarioInternoResponse:
        roles_filtro = [rol] if rol else None
        items, total = admin_usuario_repository.list_usuarios_internos(
            db, page, limit, roles_filtro
        )
        total_pages = math.ceil(total / limit) if total else 0
        return PaginatedUsuarioInternoResponse(
            items=[UsuarioSchema.model_validate(u) for u in items],
            page=page,
            limit=limit,
            total=total,
            total_pages=total_pages,
        )

    def actualizar_roles(
        self, db: Session, usuario_id: int, data: AdminUsuarioRolesUpdateRequest
    ) -> UsuarioSchema:
        usuario = admin_usuario_repository.get_by_id(db, usuario_id)
        if not usuario:
            raise ResourceNotFoundError(f"No existe un usuario con id={usuario_id}")

        usuario = admin_usuario_repository.set_roles_internos(db, usuario, data.roles)
        return UsuarioSchema.model_validate(usuario)

    def deshabilitar(self, db: Session, usuario_id: int) -> UsuarioSchema:
        usuario = admin_usuario_repository.get_by_id(db, usuario_id)
        if not usuario:
            raise ResourceNotFoundError(f"No existe un usuario con id={usuario_id}")

        revoke_all_user_tokens(db, usuario_id)
        usuario = admin_usuario_repository.set_estado(db, usuario, EstadoUsuarioEnum.INACTIVO)
        return UsuarioSchema.model_validate(usuario)

    def habilitar(self, db: Session, usuario_id: int) -> UsuarioSchema:
        usuario = admin_usuario_repository.get_by_id(db, usuario_id)
        if not usuario:
            raise ResourceNotFoundError(f"No existe un usuario con id={usuario_id}")

        usuario = admin_usuario_repository.set_estado(db, usuario, EstadoUsuarioEnum.ACTIVO)
        return UsuarioSchema.model_validate(usuario)


def get_admin_usuario_service() -> IAdminUsuarioService:
    return AdminUsuarioService()
