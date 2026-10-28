from typing import Literal

from pydantic import BaseModel, ConfigDict

from tdservice.app.schemas.response.solicitud import SolicitudDireccionEntregaSchema


class CoordenadasDestinoSnapshot(BaseModel):
    """Destino solo por coordenadas de la solicitud (sin dirección estructurada)."""

    model_config = ConfigDict(populate_by_name=True)

    modo: Literal["COORDENADAS"] = "COORDENADAS"
    solicitud_id: int
    titulo: str
    latitud: str
    longitud: str


class DireccionDestinoSnapshot(BaseModel):
    """Envío a domicilio con dirección estructurada; lat/long como referencia de mapa."""

    model_config = ConfigDict(populate_by_name=True)

    modo: Literal["DIRECCION"] = "DIRECCION"
    solicitud_id: int
    titulo: str
    latitud: str
    longitud: str
    direccion: SolicitudDireccionEntregaSchema


class LocalProveedorDestinoSnapshot(BaseModel):
    """Retiro en local del proveedor; dirección opcional si existe en BD."""

    model_config = ConfigDict(populate_by_name=True)

    modo: Literal["LOCAL_PROVEEDOR"] = "LOCAL_PROVEEDOR"
    proveedor_id: int
    local_id: int
    nombre_local: str | None = None
    direccion: SolicitudDireccionEntregaSchema | None = None
