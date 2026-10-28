"""Schemas for creating and managing requests (solicitudes) with item lists."""

from decimal import Decimal

from pydantic import BaseModel, ConfigDict, Field, field_validator

from tdservice.app.models.enums import TipoSolicitudEnum
from tdservice.app.utils.imagen_policy import CATALOGO, validar_imagen_base64
from tdservice.app.utils.referencia_entrega import (
    MAX_LONGITUD_REFERENCIA,
    validar_referencia_entrega,
)


class SolicitudCreateRequest(BaseModel):
    """
    Schema for creating a new request with item list image.

    This schema validates input data when a customer creates a request
    for products, services, mixed needs, or "Otro" category.

    Attributes:
        descripcion: Description of the items needed -- también sirve como
            base para el título mostrado en listados/notificaciones,
            calculado por el servidor (ver RequestService._derivar_titulo)
        fotos_base64: Fotos de los items, en base64, en orden
        latitud: Customer's latitude for search radius
        longitud: Customer's longitude for search radius
        radio_busqueda_km: Search radius in kilometers (default: 5.00)
        tipo_solicitud: Tipo de solicitud indicado por el cliente
        categoria_ids: Category IDs selected by the customer
        categoria_otro: Free text required when selecting category "Otro"
        fecha_expiracion: Optional expiration date for the request
    """

    descripcion: str = Field(
        ...,
        max_length=500,
        description="Description of the items needed"
    )
    fotos_base64: list[str] = Field(
        default_factory=list,
        description=(
            "Fotos de lo que el cliente quiere pedir, en base64 y en el orden "
            "en que las eligió. La primera es la portada. El tope lo gobierna "
            "el parámetro de sistema pedido_imagenes_max"
        )
    )
    latitud: Decimal = Field(
        ...,
        ge=-90,
        le=90,
        description="Latitud marcada por el cliente en el mapa (no el GPS del equipo)"
    )
    longitud: Decimal = Field(
        ...,
        ge=-180,
        le=180,
        description="Longitud marcada por el cliente en el mapa (no el GPS del equipo)"
    )
    referencia_entrega: str = Field(
        ...,
        max_length=MAX_LONGITUD_REFERENCIA,
        description="Cómo llegar al punto exacto; obligatoria"
    )
    calle_principal: str | None = Field(default=None, max_length=150)
    calle_secundaria: str | None = Field(default=None, max_length=150)
    numero_casa: str | None = Field(default=None, max_length=20)
    radio_busqueda_km: Decimal | None = Field(
        default=None,
        ge=0.5,
        le=500,
        description=(
            "Radio de búsqueda en km alrededor de la ubicación del pedido. "
            "Si no se envía, gobierna el parámetro de sistema"
        )
    )
    confirmar_sin_cobertura: bool = Field(
        default=False,
        description=(
            "El cliente ya fue avisado de que no hay negocios en el radio y "
            "aun así quiere publicar"
        )
    )
    tipo_solicitud: TipoSolicitudEnum = Field(
        ...,
        description="Tipo de solicitud: PRODUCTO, SERVICIO, PRODUCTO_Y_SERVICIO u OTRO"
    )
    categoria_ids: list[int] = Field(
        ...,
        min_length=1,
        description="Categorias seleccionadas por el cliente (minimo una)"
    )
    categoria_otro: str | None = Field(
        default=None,
        max_length=100,
        description="Texto libre obligatorio cuando se selecciona la categoria 'Otro'"
    )
    fecha_expiracion: str | None = Field(
        None,
        description="Optional expiration date for the request (ISO format)"
    )
    cliente_direccion_id: int | None = Field(
        default=None,
        description=(
            "Dirección de la libreta que precargó el formulario. Es solo "
            "procedencia: la ubicación que vale es la de este pedido"
        )
    )

    @field_validator("referencia_entrega")
    @classmethod
    def _validar_referencia(cls, v: str) -> str:
        return validar_referencia_entrega(v)

    @field_validator("fotos_base64")
    @classmethod
    def _validar_fotos(cls, v: list[str] | None) -> list[str] | None:
        if v is None:
            return v
        return [validar_imagen_base64(foto, CATALOGO) for foto in v]

    model_config = ConfigDict(
        json_schema_extra={
            "example": {
                "descripcion": "Necesito cemento, pintura y herramientas para una obra pequena.",
                "fotos_base64": ["iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="],
                "latitud": -2.8960,
                "longitud": -79.0052,
                "referencia_entrega": "Casa verde, portón negro, junto a la panadería",
                "calle_principal": "Av. Solano",
                "calle_secundaria": "Remigio Crespo",
                "numero_casa": "4-52",
                "radio_busqueda_km": 8,
                "tipo_solicitud": "PRODUCTO",
                "categoria_ids": [1],
                "categoria_otro": None,
                "fecha_expiracion": "2026-03-20",
                "cliente_direccion_id": None
            }
        }
    )


class SolicitudUpdateRequest(BaseModel):
    """Schema for updating an existing request (solicitud).

    All fields are optional; only provided fields will be updated.

    Attributes:
        descripcion: New description of items needed (optional) -- si se
            manda, el servidor recalcula el título mostrado a partir de
            este texto (ver RequestService._derivar_titulo)
        fotos_base64: Reemplazo completo de las fotos (opcional)
        latitud: New latitude (optional)
        longitud: New longitude (optional)
        radio_busqueda_km: New search radius (optional)
        fecha_expiracion: New expiration date (ISO string) (optional)
    """

    descripcion: str | None = Field(
        default=None, max_length=500
    )
    fotos_base64: list[str] | None = Field(
        default=None,
        description=(
            "Reemplaza por completo las fotos del pedido. Omitirlo las deja "
            "como están; mandar una lista vacía las quita todas"
        )
    )
    latitud: Decimal | None = Field(
        default=None, ge=-90, le=90
    )
    longitud: Decimal | None = Field(
        default=None, ge=-180, le=180
    )
    referencia_entrega: str | None = Field(
        default=None, max_length=MAX_LONGITUD_REFERENCIA
    )
    calle_principal: str | None = Field(default=None, max_length=150)
    calle_secundaria: str | None = Field(default=None, max_length=150)
    numero_casa: str | None = Field(default=None, max_length=20)
    radio_busqueda_km: Decimal | None = Field(
        default=None, ge=0.5, le=500
    )
    tipo_solicitud: TipoSolicitudEnum | None = Field(
        default=None,
        description="Tipo de solicitud indicado por el cliente"
    )
    categoria_ids: list[int] | None = Field(
        default=None, min_length=1
    )
    categoria_otro: str | None = Field(
        default=None, max_length=100
    )
    fecha_expiracion: str | None = Field(
        default=None
    )
    cliente_direccion_id: int | None = Field(
        default=None
    )
    confirmar_sin_cobertura: bool = Field(
        default=False,
        description=(
            "El cliente ya fue avisado de que no hay negocios en el radio de "
            "la ubicación nueva y aun así quiere guardar el cambio"
        )
    )

    @field_validator("referencia_entrega")
    @classmethod
    def _validar_referencia(cls, v: str | None) -> str | None:
        return validar_referencia_entrega(v) if v is not None else None

    @field_validator("fotos_base64")
    @classmethod
    def _validar_fotos(cls, v: list[str] | None) -> list[str] | None:
        if v is None:
            return v
        return [validar_imagen_base64(foto, CATALOGO) for foto in v]

    model_config = ConfigDict(
        json_schema_extra={
            "example": {
                "descripcion": "Actualizar la descripción",
                "fotos_base64": ["iVBORw0KGgoAAAANSUhEUgAAA..."],
                "latitud": -0.2200,
                "longitud": -78.5100,
                "radio_busqueda_km": 8.0,
                "tipo_solicitud": "PRODUCTO_Y_SERVICIO",
                "categoria_ids": [1, 4],
                "categoria_otro": "Otra categoria puntual",
                "fecha_expiracion": "2026-03-01"
            }
        }
    )
