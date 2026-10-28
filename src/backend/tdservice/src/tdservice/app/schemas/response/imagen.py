from uuid import UUID

from pydantic import BaseModel, ConfigDict


class ImagenSchema(BaseModel):
    """Metadatos de una imagen. Los bytes se piden aparte, en binario."""

    model_config = ConfigDict(from_attributes=True)

    id: UUID
    mime_type: str


class ImagenIdSchema(BaseModel):
    """Schema de respuesta con solo el ID de la imagen."""

    id: UUID
