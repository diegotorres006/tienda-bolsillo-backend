from datetime import datetime
from typing import Any

from pydantic import BaseModel


class ParametroSistemaSchema(BaseModel):
    clave: str
    valor: Any
    descripcion: str | None
    actualizado_por_usuario_id: int | None
    updated_at: datetime

    model_config = {"from_attributes": True}
