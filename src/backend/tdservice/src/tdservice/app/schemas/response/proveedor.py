from datetime import date, datetime
from uuid import UUID

from pydantic import BaseModel, ConfigDict

from tdservice.app.models.enums import (
    EstadoLocalEnum,
    EstadoProveedorEnum,
    SexoEnum,
    TipoLocalEnum,
    TipoPersonaEnum,
)
from tdservice.app.schemas.response.direccion import DireccionSchema
from tdservice.app.schemas.response.telefono import TelefonoSchema


class LocalProveedorBaseSchema(BaseModel):
    """Schema de local de proveedor para respuestas públicas."""

    model_config = ConfigDict(from_attributes=True)

    id: int
    proveedor_id: int
    matriz_id: int | None = None
    tipo_local: TipoLocalEnum
    codigo_local: str
    nombre_local: str | None = None
    estado: EstadoLocalEnum
    telefonos: list[TelefonoSchema] = []
    direcciones: list[DireccionSchema] = []


class ProveedorSchema(BaseModel):
    """
    Schema de proveedor para respuestas completas (perfil del usuario autenticado).
    Incluye todos los datos sensibles y IDs de relaciones.
    """

    model_config = ConfigDict(from_attributes=True)

    id: int
    # Nullable desde la migración 097: se mudó a Nivel 1 (junto a RUC/cédula).
    tipo_persona: TipoPersonaEnum | None = None
    # Nullable desde el registro por niveles (Nivel 0 no lo pide todavía).
    ruc: str | None = None
    cedula: str | None = None
    codigo_proveedor: str
    nombre_comercial: str | None = None
    razon_social: str | None = None
    primer_nombre_representante: str | None = None
    segundo_nombre_representante: str | None = None
    apellido_paterno_representante: str | None = None
    apellido_materno_representante: str | None = None
    fecha_nacimiento_representante: date | None = None
    sexo_representante: SexoEnum | None = None
    fecha_inicio_actividad_comercial: date | None = None
    vendedor_asignado: str | None = None
    estado: EstadoProveedorEnum
    foto_perfil_id: UUID | None = None
    created_at: datetime
    updated_at: datetime
    # IDs de relaciones (no objetos completos)
    telefono_ids: list[int] = []
    direccion_ids: list[int] = []
    local_ids: list[int] = []
    categoria_ids: list[int] = []
    # Si está en False, cada pedido reservado espera la confirmación
    # manual del proveedor antes de que el cliente pueda pagar.
    acepta_pedidos_automaticamente: bool = True
    # Cuando no es None, la sesión actual es una cuenta delegada de sucursal
    # (Fase 2 / HU-2a), no el dueño -- este Proveedor es el de su red, pero
    # solo debe operar/ver el local indicado, y no gestionar otros miembros.
    mi_local_operado_id: int | None = None


class ProveedorPublicSchema(BaseModel):
    """
    Schema de proveedor para respuestas públicas
    Excluye datos sensibles: cedula, telefono_ids.
    Incluye RUC y locales completos
    """

    model_config = ConfigDict(from_attributes=True)

    id: int
    # Nullable desde la migración 097: se mudó a Nivel 1 (junto a RUC/cédula).
    tipo_persona: TipoPersonaEnum | None = None
    # Nullable desde el registro por niveles (Nivel 0 no lo pide todavía).
    ruc: str | None = None
    codigo_proveedor: str
    nombre_comercial: str | None = None
    razon_social: str | None = None
    primer_nombre_representante: str | None = None
    segundo_nombre_representante: str | None = None
    apellido_paterno_representante: str | None = None
    apellido_materno_representante: str | None = None
    fecha_nacimiento_representante: date | None = None
    sexo_representante: SexoEnum | None = None
    fecha_inicio_actividad_comercial: date | None = None
    vendedor_asignado: str | None = None
    estado: EstadoProveedorEnum
    foto_perfil_id: UUID | None = None
    created_at: datetime
    updated_at: datetime
    # IDs de direcciones y locales completos (sin telefono_ids por privacidad)
    direccion_ids: list[int] = []
    categoria_ids: list[int] = []
    locales: list[LocalProveedorBaseSchema] = []
