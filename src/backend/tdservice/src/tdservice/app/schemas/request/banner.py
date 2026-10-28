from datetime import datetime

from pydantic import BaseModel, Field, field_validator

from tdservice.app.utils.imagen_policy import BANNER, validar_imagen_base64_opcional


class BannerCreateRequest(BaseModel):
    contenido_base64: str = Field(...)
    titulo: str | None = Field(None, max_length=120)
    orden: int = 0
    fecha_inicio: datetime | None = None
    fecha_fin: datetime | None = None

    @field_validator("contenido_base64")
    @classmethod
    def _validar_imagen(cls, v: str | None) -> str | None:
        return validar_imagen_base64_opcional(v, BANNER)


class BannerUpdateRequest(BaseModel):
    contenido_base64: str | None = None
    titulo: str | None = Field(None, max_length=120)
    activo: bool | None = None
    orden: int | None = None
    fecha_inicio: datetime | None = None
    fecha_fin: datetime | None = None

    @field_validator("contenido_base64")
    @classmethod
    def _validar_imagen(cls, v: str | None) -> str | None:
        return validar_imagen_base64_opcional(v, BANNER)
