from datetime import datetime
from uuid import UUID

from pydantic import BaseModel, ConfigDict

from tdservice.app.models.enums import EstadoCustodiaEnum, MotivoAnulacionEnum
from tdservice.app.schemas.response.oferta import LocalInfoSchema

from .entrega import EntregaResponse


class ImagenTransferenciaResponse(BaseModel):
    """Metadatos del comprobante. Los bytes se piden en
    GET /transacciones/{id}/imagen: incrustarlos acá hacía que cualquier
    listado de transacciones arrastrara todas las fotos."""

    model_config = ConfigDict(from_attributes=True)

    id: UUID
    mime_type: str
    created_at: datetime | None = None


class BancoResponse(BaseModel):
    """Respuesta con datos del banco."""

    model_config = ConfigDict(from_attributes=True)

    id: int
    nombre_banco: str
    codigo_banco: str | None = None
    tipo_entidad: str
    estado: str


class CuentaResponse(BaseModel):
    """Respuesta con datos de una cuenta bancaria."""

    model_config = ConfigDict(from_attributes=True)

    id: int
    banco_id: int
    usuario_id: int
    numero_cuenta: str
    tipo_cuenta: str
    nombre_titular: str
    ci_ruc: str
    email: str | None = None
    estado: str
    banco: BancoResponse | None = None
    created_at: datetime | None = None
    updated_at: datetime | None = None


class CuentaParaPagoResponse(BaseModel):
    """Datos de la cuenta de un proveedor visibles para cualquier usuario
    autenticado (GET /cuentas/proveedor/{id}) -- lo mínimo que un cliente
    necesita para transferirle y verificar al titular antes de pagar.

    A diferencia de CuentaResponse, no incluye `usuario_id` ni `email`: son
    datos internos/de contacto del proveedor que ningún flujo de pago
    muestra, y no hay motivo para que cualquier autenticado (o incluso otro
    proveedor) pueda enumerarlos por esta vía."""

    model_config = ConfigDict(from_attributes=True)

    id: int
    banco_id: int
    numero_cuenta: str
    tipo_cuenta: str
    nombre_titular: str
    ci_ruc: str
    estado: str
    banco: BancoResponse | None = None


class TransferenciaResponse(BaseModel):
    """Respuesta con datos de una transferencia bancaria."""

    model_config = ConfigDict(from_attributes=True)

    id: int
    cuenta_origen_id: int | None = None
    cuenta_destino_id: int
    transaccion_id: int | None = None
    referencia: str | None = None
    fecha_transferencia: datetime | None = None
    cuenta_origen: CuentaResponse | None = None
    cuenta_destino: CuentaResponse | None = None


class TransaccionResponse(BaseModel):
    """Respuesta con los datos completos de una transacción."""

    model_config = ConfigDict(from_attributes=True)

    id: int
    orden_id: int | None = None
    cliente_id: int
    proveedor_id: int
    monto_total: float
    comision_plataforma: float | None = None
    url_foto_transferencia: str | None = None
    metodo_pago: str
    fecha_pago: datetime | None = None
    fecha_entrega: datetime | None = None
    codigo_verificacion: str | None = None
    # Dónde está el dinero. Con SIN_CUSTODIA el pago fue directo entre las
    # partes y la plataforma no puede garantizar una devolución.
    motivo_anulacion: MotivoAnulacionEnum | None = None
    nota_anulacion: str | None = None
    estado_custodia: EstadoCustodiaEnum = EstadoCustodiaEnum.SIN_CUSTODIA
    fecha_liberacion_custodia: datetime | None = None
    fecha_reembolso_custodia: datetime | None = None
    estado: str
    created_at: datetime | None = None
    updated_at: datetime | None = None
    imagen: ImagenTransferenciaResponse | None = None
    transferencias: list[TransferenciaResponse] = []
    entrega: EntregaResponse | None = None

    local: LocalInfoSchema | None = None


class PaginatedTransaccionResponse(BaseModel):
    items: list[TransaccionResponse]
    page: int
    limit: int
    total: int
    total_pages: int
