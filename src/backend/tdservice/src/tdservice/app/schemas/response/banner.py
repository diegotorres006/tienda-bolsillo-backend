from datetime import datetime
from uuid import UUID

from pydantic import BaseModel, ConfigDict


class BannerSchema(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    mime_type: str
    titulo: str | None
    activo: bool
    orden: int
    fecha_inicio: datetime | None
    fecha_fin: datetime | None
    created_at: datetime
    updated_at: datetime


class BannerListResponse(BaseModel):
    items: list[BannerSchema]
