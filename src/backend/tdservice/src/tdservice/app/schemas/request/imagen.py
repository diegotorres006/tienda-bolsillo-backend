
from pydantic import BaseModel, Field, field_validator

from tdservice.app.utils.imagen_policy import AVATAR, validar_imagen_base64_opcional


class ImagenCreateRequest(BaseModel):
    """Schema de request para crear una imagen."""

    contenido_base64: str = Field(
        ..., description="Contenido de la imagen en formato base64"
    )

    @field_validator("contenido_base64")
    @classmethod
    def _validar_imagen(cls, v: str | None) -> str | None:
        return validar_imagen_base64_opcional(v, AVATAR)


class ImagenUpdateRequest(BaseModel):
    """Schema de request para actualizar una imagen."""

    contenido_base64: str = Field(
        ..., description="Contenido de la imagen en formato base64"
    )

    @field_validator("contenido_base64")
    @classmethod
    def _validar_imagen(cls, v: str | None) -> str | None:
        return validar_imagen_base64_opcional(v, AVATAR)
