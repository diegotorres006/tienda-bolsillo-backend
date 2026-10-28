from datetime import datetime

from pydantic import BaseModel


class CounterpartSummaryResponse(BaseModel):
    id: int
    tipo: str
    nombre: str


class EntregaListPaymentResponse(BaseModel):
    estado: str
    monto_total: float
    metodo_pago: str


class EntregaListDeliveryResponse(BaseModel):
    metodo_entrega: str
    estado_entrega: str
    codigo_seguimiento: str | None = None
    codigo_confirmacion: str | None = None


class EntregaListItemResponse(BaseModel):
    entrega_id: int
    transaccion_id: int
    orden_id: int | None = None
    titulo: str
    descripcion: str = ""
    solicitud_created_at: datetime | None = None
    counterpart: CounterpartSummaryResponse
    payment: EntregaListPaymentResponse
    delivery: EntregaListDeliveryResponse
    sort_at: datetime | None = None
    updated_at: datetime | None = None


class PaginatedEntregaListResponse(BaseModel):
    items: list[EntregaListItemResponse]
    page: int
    limit: int
    total: int
    total_pages: int
