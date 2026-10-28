from datetime import datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict

from tdservice.app.models.enums import EstadoDocumentoEnum, TipoDocumentoEnum


class DocumentoUsuarioSchema(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    tipo_documento: TipoDocumentoEnum
    nombre_archivo: str
    observaciones: str | None = None
    verificado: bool
    verificado_por: int | None = None
    fecha_verificacion: datetime | None = None
    estado: EstadoDocumentoEnum
    created_at: datetime
    updated_at: datetime
    owner_type: Literal["CLIENTE", "PROVEEDOR"]
    download_url: str