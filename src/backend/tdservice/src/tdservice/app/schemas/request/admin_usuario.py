
from pydantic import BaseModel, EmailStr, Field, field_validator

from tdservice.app.core.permissions import ROLES_INTERNOS
from tdservice.app.models.enums import RolUsuarioEnum


def _validar_roles_internos(roles: list[RolUsuarioEnum]) -> list[RolUsuarioEnum]:
    invalidos = [r for r in roles if r not in ROLES_INTERNOS]
    if invalidos:
        raise ValueError(
            f"Roles no permitidos para usuarios internos: {invalidos}. "
            f"Roles validos: {sorted(r.value for r in ROLES_INTERNOS)}"
        )
    return roles


class AdminUsuarioCreateRequest(BaseModel):
    email: EmailStr
    password: str = Field(..., min_length=8, description="Password minimo 8 caracteres")
    roles: list[RolUsuarioEnum] = Field(
        ..., min_length=1, description="Roles internos a asignar al crear el usuario"
    )

    @field_validator("roles")
    @classmethod
    def _check_roles(cls, roles: list[RolUsuarioEnum]) -> list[RolUsuarioEnum]:
        return _validar_roles_internos(roles)


class AdminUsuarioRolesUpdateRequest(BaseModel):
    roles: list[RolUsuarioEnum] = Field(
        ..., min_length=1, description="Roles internos que quedaran activos para el usuario"
    )

    @field_validator("roles")
    @classmethod
    def _check_roles(cls, roles: list[RolUsuarioEnum]) -> list[RolUsuarioEnum]:
        return _validar_roles_internos(roles)
