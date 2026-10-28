from datetime import datetime
from decimal import Decimal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field

from tdservice.app.models.enums import (
    EstadoSolicitudEnum,
    TipoEntregaOfertaEnum,
    TipoSolicitudEnum,
)


class CategoriaResumenSchema(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    sector_id: int
    nombre: str


class SolicitudDescartadaSchema(BaseModel):
    """Respuesta al descartar una solicitud como proveedor."""

    model_config = ConfigDict(from_attributes=True)

    proveedor_id: int
    solicitud_id: int
    created_at: datetime


class SolicitudDireccionEntregaSchema(BaseModel):
    """Destino de un pedido.

    Desde la migración 078 se arma con el snapshot del propio pedido: la
    coordenada la marcó el cliente en el mapa y la referencia es obligatoria.
    Provincia/cantón/parroquia se derivan de esa coordenada, así que llegan
    vacías mientras el reverse geocoding no resuelva; las calles son detalle
    opcional.
    """

    model_config = ConfigDict(from_attributes=True)

    id: int | None = None
    provincia_id: int | None = None
    provincia_nombre: str = ""
    canton_id: int | None = None
    canton_nombre: str = ""
    parroquia_id: int | None = None
    parroquia_nombre: str | None = None
    calle_principal: str | None = None
    calle_secundaria: str | None = None
    numero_casa: str | None = None
    referencia: str


class SolicitudSchema(BaseModel):
    """Schema de solicitud para respuestas genéricas (detalle de solicitud)."""

    model_config = ConfigDict(from_attributes=True)

    id: int
    titulo: str
    descripcion: str
    tipo_solicitud: TipoSolicitudEnum
    # Portada. Se mantiene para que las tarjetas y el chat sigan pidiendo una
    # sola foto; el detalle usa imagenes_ids.
    imagen_id: UUID | None = None
    imagenes_ids: list[UUID] = Field(default_factory=list)
    categoria_id: int | None = None
    categoria_otro: str | None = None
    categorias: list[CategoriaResumenSchema] = Field(default_factory=list)
    direccion_entrega: SolicitudDireccionEntregaSchema | None = None
    estado: EstadoSolicitudEnum
    created_at: datetime
    updated_at: datetime
    fecha_cierre: datetime | None = None
    fecha_expiracion: datetime | None = None


class SolicitudCreateResponse(BaseModel):
    """
    Response schema for successful request creation.

    Returns the created request data with all relevant information
    for the client to track their request.

    Attributes:
        id: Request ID in the system
        cliente_id: ID of the customer who created the request
        titulo: Title of the request
        descripcion: Description of the items needed
        tipo_solicitud: Type of request (PRODUCTO, SERVICIO, PRODUCTO_Y_SERVICIO u OTRO)
        imagen_id: Foto de portada
        imagenes_ids: Todas las fotos, en el orden que eligió el cliente
        latitud: Customer's latitude
        longitud: Customer's longitude
        radio_busqueda_km: Search radius in kilometers
        fecha_expiracion: Optional expiration date
        estado: Current status of the request
        created_at: Timestamp of creation
        updated_at: Timestamp of last update
    """

    model_config = ConfigDict(from_attributes=True)

    id: int
    cliente_id: int
    titulo: str
    descripcion: str
    tipo_solicitud: TipoSolicitudEnum
    # Portada. Se mantiene para que las tarjetas y el chat sigan pidiendo una
    # sola foto; el detalle usa imagenes_ids.
    imagen_id: UUID | None = None
    imagenes_ids: list[UUID] = Field(default_factory=list)
    categoria_id: int | None = None
    categoria_otro: str | None = None
    categorias: list[CategoriaResumenSchema] = Field(default_factory=list)
    direccion_entrega: SolicitudDireccionEntregaSchema | None = None
    latitud: Decimal
    longitud: Decimal
    radio_busqueda_km: Decimal
    fecha_expiracion: datetime | None = None
    estado: EstadoSolicitudEnum
    created_at: datetime
    updated_at: datetime
    fecha_cierre: datetime | None = None


class SolicitudListSchema(SolicitudSchema):
    """Schema para listar solicitudes con información mínima requerida."""

    cantidad_ofertas: int


class PaginatedRequestsResponse(BaseModel):
    """Schema de respuesta paginada para listado de solicitudes."""

    items: list[SolicitudListSchema]
    page: int
    limit: int
    total: int
    total_pages: int


class OfertaPendientePagoItem(BaseModel):
    """Item de oferta aceptada pendiente de pago, con datos de la solicitud y proveedor."""

    solicitud_id: int
    solicitud_titulo: str
    oferta_id: int
    proveedor_id: int
    nombre_proveedor: str | None = None
    monto_total: Decimal
    tipo_entrega_seleccionado: TipoEntregaOfertaEnum | None = None
    fecha_aceptacion: datetime | None = None
    # Hasta cuándo puede pagar antes de que la reserva se libere sola.
    fecha_vencimiento_reserva: datetime | None = None
    created_at: datetime


class PaginatedOfertasPendientesPagoResponse(BaseModel):
    """Respuesta paginada de ofertas aceptadas pendientes de pago."""

    items: list[OfertaPendientePagoItem]
    page: int
    limit: int
    total: int
    total_pages: int


class SolicitudReclamoSchema(BaseModel):
    """Soft lock de una solicitud a favor de un local (Brecha 5, HU-2a):
    evita que dos locales de la misma red la oferten a la vez."""

    solicitud_id: int
    local_id: int
    expira_en: datetime
