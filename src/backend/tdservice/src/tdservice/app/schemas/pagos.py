from datetime import datetime
from decimal import Decimal
from uuid import UUID

from pydantic import BaseModel, Field


class CheckoutRequest(BaseModel):
    local_id: int | None = Field(default=None, gt=0, description="Matriz o sucursal; si se omite, usa la matriz o el local delegado")
    # proveedor_id NO viaja aqui -- se deriva del JWT (Depends(get_current_user)
    # + get_provider) para que un proveedor no pueda iniciar/pisar el pago de otro.
    plan_id: int = Field(..., description="ID del plan que desea adquirir")
    request_id: UUID | None = Field(default=None, description="Clave estable para reintentar el mismo intento sin crear otro cobro")
    
class CheckoutResponse(BaseModel):
    local_id: int
    transaction_id: str = Field(..., description="Referencia única generada por Tienda Bolsillo")
    deeplink: str = Field(..., description="Enlace de pago para redirigir al usuario")
    amount: Decimal
    status: str
    expires_at: datetime | None = None
    suscripcion_activada: bool = False
    
class VerifyPaymentRequest(BaseModel):
    transaction_ref: str = Field(..., description="Referencia interna de la transacción (creada por nuestro backend)")
    
class VerifyPaymentResponse(BaseModel):
    local_id: int | None = None
    bono_dias: int = 0
    fecha_inicio_periodo_pagado: datetime | None = None
    fecha_vencimiento: datetime | None = None
    status: str = Field(..., description="Estado del pago (ej. APPROVED, PENDING, REVERSED)")
    mensaje: str = Field(..., description="Mensaje para mostrar al usuario")
    suscripcion_activada: bool = Field(..., description="Indica si el plan fue activado exitosamente")


class AdminSuscripcionItem(BaseModel):
    local_id: int
    local_nombre: str | None = None
    proveedor_id: int
    proveedor_nombre: str
    plan_nombre: str
    estado_suscripcion: str
    fecha_vencimiento: datetime | None

class AdminHistorialItem(BaseModel):
    transaccion_id: str
    proveedor_nombre: str
    local_nombre: str | None = None
    plan_nombre: str | None = None
    gateway: str
    monto: Decimal
    estado_pago: str
    provider_status: str | None = None
    fecha_creacion: datetime


class MiSuscripcionResponse(BaseModel):
    local_id: int
    local_nombre: str | None = None
    plan_nombre: str
    estado: str
    fecha_vencimiento: datetime | None
    dias_restantes: int | None = Field(
        None, description="Dias hasta fecha_vencimiento; None si no aplica"
    )
    aviso_umbral: int | None = Field(
        None, description="Días restantes durante los últimos 10 días; 0 al vencer; None fuera de la ventana"
    )

    mensaje_renovacion: str | None = None
    requiere_suscripcion: bool = False
