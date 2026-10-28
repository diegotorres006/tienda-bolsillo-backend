from datetime import datetime

from pydantic import BaseModel, ConfigDict


class SectorSimpleResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    nombre: str


class CategoriaResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    sector_id: int
    nombre: str
    descripcion: str | None = None
    estado: str
    created_at: datetime
    updated_at: datetime
    sector: SectorSimpleResponse | None = None
