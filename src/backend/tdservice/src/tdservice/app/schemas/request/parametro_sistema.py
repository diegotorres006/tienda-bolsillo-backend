from typing import Any

from pydantic import BaseModel, Field


class ParametroSistemaUpsertRequest(BaseModel):
    valor: Any = Field(..., description="Nuevo valor del parametro (JSON: numero, texto, booleano u objeto)")
    descripcion: str | None = Field(None, max_length=255)
