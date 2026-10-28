from decimal import Decimal

from pydantic import BaseModel, ConfigDict


class DetalleOfertaSchema(BaseModel):
    """Schema de detalle de oferta para respuestas genéricas."""

    model_config = ConfigDict(from_attributes=True)

    id: int
    oferta_id: int
    nombre_producto: str | None = None
    descripcion_producto: str | None = None
    precio_unitario: Decimal | None = None
    cantidad: int | None = None
    subtotal_linea: Decimal | None = None

