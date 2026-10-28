from datetime import datetime

from pydantic import BaseModel, ConfigDict


class FavoritoSchema(BaseModel):
    """Respuesta de un proveedor marcado como favorito por un cliente."""

    model_config = ConfigDict(from_attributes=True)

    cliente_id: int
    proveedor_id: int
    created_at: datetime
