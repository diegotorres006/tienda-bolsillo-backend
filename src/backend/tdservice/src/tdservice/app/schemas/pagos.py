from decimal import Decimal

from pydantic import BaseModel, Field


class CheckoutRequest(BaseModel):
    # proveedor_id NO viaja aqui -- se deriva del JWT (Depends(get_current_user)
    # + get_provider) para que un proveedor no pueda iniciar/pisar el pago de otro.
    plan_id: int = Field(..., description="ID del plan que desea adquirir")
    
class CheckoutResponse(BaseModel):
    transaction_id: str = Field(..., description="ID de la transacción generado por Deuna")
    deeplink: str = Field(..., description="Enlace de pago para redirigir al usuario")
    
class VerifyPaymentRequest(BaseModel):
    transaction_ref: str = Field(..., description="Referencia interna de la transacción (creada por nuestro backend)")
    
class VerifyPaymentResponse(BaseModel):
    status: str = Field(..., description="Estado del pago (ej. APPROVED, PENDING, REVERSED)")
    mensaje: str = Field(..., description="Mensaje para mostrar al usuario")
    suscripcion_activada: bool = Field(..., description="Indica si el plan fue activado exitosamente")

from datetime import datetime


class AdminSuscripcionItem(BaseModel):
    proveedor_id: int
    proveedor_nombre: str
    plan_nombre: str
    estado_suscripcion: str
    fecha_vencimiento: datetime | None

class AdminHistorialItem(BaseModel):
    transaccion_id: str
    proveedor_nombre: str
    monto: Decimal
    estado_pago: str
    fecha_creacion: datetime


class MiSuscripcionResponse(BaseModel):
    plan_nombre: str
    estado: str
    fecha_vencimiento: datetime | None
    dias_restantes: int | None = Field(
        None, description="Dias hasta fecha_vencimiento; None si no aplica"
    )
    aviso_umbral: int | None = Field(
        None, description="10, 5 o 2 si hoy corresponde mostrar el aviso de renovacion; None si no"
    )
