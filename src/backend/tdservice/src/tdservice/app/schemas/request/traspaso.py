
from pydantic import BaseModel


class TraspasoCreateRequest(BaseModel):
    """Propone trasladar una Solicitud (o, si se indica `oferta_id`, una
    Oferta ya activa de esa Solicitud) a otro local de la misma red."""

    destino_local_id: int
    oferta_id: int | None = None


class CadenaEscalamientoUpdateRequest(BaseModel):
    """Nuevo orden de la cadena de escalamiento: IDs de local en el orden
    deseado. No hace falta incluir todos los locales del proveedor -- los
    que falten quedan al final, en su orden de alta."""

    local_ids: list[int]
