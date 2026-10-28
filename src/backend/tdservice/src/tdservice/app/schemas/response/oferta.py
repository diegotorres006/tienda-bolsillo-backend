import enum
from datetime import datetime
from decimal import Decimal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field

from tdservice.app.models.enums import EstadoOfertaEnum, TipoEntregaOfertaEnum
from tdservice.app.schemas.response.detalle_oferta import DetalleOfertaSchema


class OfertaEntregaSchema(BaseModel):
    tipo_entrega: TipoEntregaOfertaEnum
    recargo: Decimal
    total: Decimal
    seleccionada: bool = False
    tiempo_estimado_minutos: int = 0


class OfertaEnvioSchema(OfertaEntregaSchema):
    tiempo_estimado_minutos: int


class OfertaLogisticaSchema(BaseModel):
    retiro_tienda: OfertaEntregaSchema | None = None
    envio_domicilio: OfertaEnvioSchema | None = None


class OfertaSchema(BaseModel):
    """Schema de oferta para respuestas genéricas (detalle de oferta)."""

    model_config = ConfigDict(from_attributes=True)

    id: int
    solicitud_id: int
    proveedor_id: int
    local_id: int
    descripcion: str
    subtotal_productos: Decimal
    total_minimo: Decimal
    total_final: Decimal | None = None
    tipo_entrega_seleccionado: TipoEntregaOfertaEnum | None = None
    logistica: OfertaLogisticaSchema
    acepta_pago_local: bool
    acepta_transferencia: bool
    # Portada; el detalle usa imagenes_ids.
    imagen_id: UUID | None = None
    imagenes_ids: list[UUID] = Field(default_factory=list)
    # Evidencia alternativa a la foto: descripción libre y/o proforma
    # adjunta. tiene_proforma no expone el PDF -- se descarga aparte por
    # GET /offers/{id}/proforma.
    descripcion_evidencia: str | None = None
    tiene_proforma: bool = False
    fecha_aceptacion: datetime | None = None
    # Relojes del pedido: confirmación del proveedor primero, pago después.
    fecha_vencimiento_confirmacion: datetime | None = None
    fecha_vencimiento_reserva: datetime | None = None
    estado: EstadoOfertaEnum
    created_at: datetime
    updated_at: datetime
    detalles: list[DetalleOfertaSchema] = Field(default_factory=list)
    distancia_conduccion_km: float | None = None
    modo_calculo_distancia: str | None = None


class OfertaListSchema(BaseModel):
    """Schema de oferta para listados (sin detalles completos)."""

    model_config = ConfigDict(from_attributes=True)

    id: int
    solicitud_id: int
    proveedor_id: int
    local_id: int
    descripcion: str
    subtotal_productos: Decimal
    total_minimo: Decimal
    total_final: Decimal | None = None
    tipo_entrega_seleccionado: TipoEntregaOfertaEnum | None = None
    logistica: OfertaLogisticaSchema
    acepta_pago_local: bool
    acepta_transferencia: bool
    # Portada; el detalle usa imagenes_ids.
    imagen_id: UUID | None = None
    imagenes_ids: list[UUID] = Field(default_factory=list)
    descripcion_evidencia: str | None = None
    tiene_proforma: bool = False
    fecha_aceptacion: datetime | None = None
    # Relojes del pedido: confirmación del proveedor primero, pago después.
    fecha_vencimiento_confirmacion: datetime | None = None
    fecha_vencimiento_reserva: datetime | None = None
    estado: EstadoOfertaEnum
    created_at: datetime
    updated_at: datetime
    distancia_conduccion_km: float | None = None
    modo_calculo_distancia: str | None = None


class DistanciaEstimadaSchema(BaseModel):
    """Distancia entre el local del proveedor y el cliente, calculada ANTES
    de crear la oferta -- mismo cálculo que se guarda en la oferta ya
    creada (`OfertaSchema.distancia_conduccion_km`), para que el proveedor
    tenga ese dato a la vista al decidir el costo de envío.

    Ambos campos vienen en null si falta alguna coordenada (solicitud sin
    ubicación, local sin dirección activa) -- el frontend debe ocultar el
    dato en vez de mostrar un cero engañoso.
    """

    distancia_km: float | None = None
    modo_calculo: str | None = None


class OfferReadinessSchema(BaseModel):
    """
    Prerequisitos del proveedor para poder emitir ofertas.

    - tiene_cuenta_bancaria: requerido para ofertar (el cliente necesita
      saber dónde pagar).
    - local_con_coordenadas: no bloquea, pero sin coordenadas la oferta
      se muestra al final del listado del cliente (sin distancia).
    """

    tiene_cuenta_bancaria: bool
    local_con_coordenadas: bool
    puede_ofertar: bool


class PaginatedOffersResponse(BaseModel):
    """Schema de respuesta paginada para listado de ofertas."""

    items: list[OfertaListSchema]
    page: int
    limit: int
    total: int
    total_pages: int


class ProveedorInfoSchema(BaseModel):
    """Información básica del proveedor para mostrar en ofertas."""

    model_config = ConfigDict(from_attributes=True)

    id: int
    usuario_id: int
    nombre_comercial: str | None = None
    razon_social: str | None = None
    foto_perfil_id: UUID | None = None
    calificacion_promedio: float | None = None
    calificacion_total: int = 0
    # Porcentaje de pedidos que este negocio llevó a buen término. Es null
    # mientras no tenga historia suficiente: mostrar un porcentaje calculado
    # sobre uno o dos pedidos diría más del azar que del negocio.
    cumplimiento_porcentaje: int | None = None
    cumplimiento_pedidos: int = 0
    # Si el negocio confirma a mano, el cliente no puede pagar al aceptar: el
    # pedido queda esperando. La app lo necesita antes de pedirle el
    # comprobante, para no hacerle subir una foto que se va a descartar.
    confirma_manualmente: bool = False


class LocalInfoSchema(BaseModel):
    """Información básica del local para mostrar en ofertas."""

    model_config = ConfigDict(from_attributes=True)

    id: int
    nombre_local: str | None = None
    direccion_resumida: str | None = None
    latitud: float | None = None
    longitud: float | None = None
    avenida_principal: str | None = None
    avenida_secundaria: str | None = None
    numero_casa: str | None = None
    referencia: str | None = None
    detalles: str | None = None


class OfertaOrdenadaSchema(BaseModel):
    """
    Schema de oferta con información de distancia y ordenamiento ponderado.
    """

    model_config = ConfigDict(from_attributes=True)

    id: int
    solicitud_id: int
    proveedor_id: int
    local_id: int
    descripcion: str
    # None cuando precio_visible=False: el cliente todavía no llegó a Nivel 1
    # aprobado y no debe recibir el precio real, ni siquiera oculto en el
    # payload (ver OfferService._build_oferta_ordenada_schema).
    subtotal_productos: Decimal | None = None
    total_minimo: Decimal | None = None
    total_final: Decimal | None = None
    precio_visible: bool = True
    tipo_entrega_seleccionado: TipoEntregaOfertaEnum | None = None
    logistica: OfertaLogisticaSchema
    acepta_pago_local: bool
    acepta_transferencia: bool
    # Portada; el detalle usa imagenes_ids.
    imagen_id: UUID | None = None
    imagenes_ids: list[UUID] = Field(default_factory=list)
    descripcion_evidencia: str | None = None
    tiene_proforma: bool = False
    fecha_aceptacion: datetime | None = None
    # Relojes del pedido: confirmación del proveedor primero, pago después.
    fecha_vencimiento_confirmacion: datetime | None = None
    fecha_vencimiento_reserva: datetime | None = None
    estado: EstadoOfertaEnum
    created_at: datetime
    updated_at: datetime
    detalles: list[DetalleOfertaSchema] = Field(default_factory=list)
    distancia_conduccion_km: float | None = None  # distancia por carretera (driving)
    modo_calculo_distancia: str | None = None      # 'google_driving' | 'haversine'
    score_ponderado: float | None = None
    proveedor: ProveedorInfoSchema | None = None
    local: LocalInfoSchema | None = None
    # Expiración de la solicitud a la que pertenece esta oferta — no es un
    # campo propio de la oferta (esta no expira por sí sola), pero el
    # cliente necesita saber cuánto le queda al pedido para decidir.
    solicitud_fecha_expiracion: datetime | None = None


class OfertasOrdenadasResponse(BaseModel):
    """
    Respuesta con ofertas ordenadas por precio y distancia.
    """

    ofertas: list[OfertaOrdenadaSchema]
    total_ofertas: int
    solicitud_id: int


class OrdenOfertasEnum(str, enum.Enum):
    """Criterios de ordenamiento para el listado de ofertas."""

    MEJOR_PRECIO = "mejor_precio"
    MAS_CERCANO = "mas_cercano"
    RECOMENDADO = "recomendado"
    MEJOR_TIEMPO = "mejor_tiempo"


class ModalidadEntregaEnum(str, enum.Enum):
    """Filtro de modalidad de entrega para el listado de ofertas."""

    TODAS = "todas"
    DOMICILIO = "domicilio"
    RETIRO_LOCAL = "retiro_local"


class OfertasOrdenadasPaginadasResponse(BaseModel):
    """Respuesta paginada de ofertas ordenadas y filtradas por el backend."""

    items: list[OfertaOrdenadaSchema]
    page: int
    limit: int
    total: int
    total_pages: int
    solicitud_id: int
    orden: OrdenOfertasEnum
    modalidad: ModalidadEntregaEnum
