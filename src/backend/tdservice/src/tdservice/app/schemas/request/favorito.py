from pydantic import BaseModel, Field


class FavoritoTransaccionCreateRequest(BaseModel):
    """Payload para marcar como favorito al proveedor de una transacción."""

    transaccion_id: int = Field(..., gt=0, description="ID de la transacción")
