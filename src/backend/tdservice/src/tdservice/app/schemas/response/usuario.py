from datetime import datetime

from pydantic import BaseModel, ConfigDict

from tdservice.app.models import EstadoUsuarioEnum, RolUsuarioEnum
from tdservice.app.schemas.response.cliente import ClienteSchema
from tdservice.app.schemas.response.proveedor import ProveedorSchema
from tdservice.app.schemas.response.transaccion import CuentaResponse


class UsuarioRolSchema(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    rol: RolUsuarioEnum
    activo: bool


class UsuarioSchema(BaseModel):
    """Schema básico de usuario para listados."""

    model_config = ConfigDict(from_attributes=True)

    id: int
    email: str
    estado: EstadoUsuarioEnum
    ultimo_acceso: datetime | None = None
    created_at: datetime
    roles: list[UsuarioRolSchema] = []


class PaginatedUsuarioInternoResponse(BaseModel):
    """Listado paginado de usuarios internos (staff administrativo)."""

    model_config = ConfigDict(from_attributes=True)

    items: list[UsuarioSchema] = []
    page: int
    limit: int
    total: int
    total_pages: int


class UsuarioDetalleSchema(BaseModel):
    """Schema completo de usuario con toda la información relacionada."""

    model_config = ConfigDict(from_attributes=True)

    id: int
    email: str
    cuenta_concurrente: bool
    acepta_terminos: bool
    acepta_uso_datos: bool
    fecha_aceptacion_terminos: datetime | None = None
    fecha_aceptacion_datos: datetime | None = None
    ultimo_acceso: datetime | None = None
    bloqueado_hasta: datetime | None = None
    estado: EstadoUsuarioEnum
    created_at: datetime
    updated_at: datetime
    roles: list[UsuarioRolSchema] = []
    cliente_id: int | None = None
    proveedor_id: int | None = None


class UsuarioClienteSignupResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    usuario: UsuarioDetalleSchema
    cliente: ClienteSchema
    cuentas: list[CuentaResponse] = []


class UsuarioProveedorSignupResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    usuario: UsuarioDetalleSchema
    proveedor: ProveedorSchema
    cuentas: list[CuentaResponse] = []
    solicitud_id: int | None = None
