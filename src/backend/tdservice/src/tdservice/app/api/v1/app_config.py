"""Configuración que la app necesita para armar sus formularios.

`parametros_sistema` es admin-only, y con razón: guarda umbrales internos que
al usuario final no le dicen nada. Pero algunos de esos valores gobiernan lo
que la app puede ofrecer —cuántas fotos deja adjuntar—, y hardcodearlos del
lado del cliente significaría que subir el tope exige publicar una versión
nueva.

Es una lista blanca explícita, no un volcado de la tabla: acá solo entra lo
que la app necesita para no adivinar.
"""

from fastapi import APIRouter, Depends, status
from pydantic import BaseModel
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.security import get_current_user
from tdservice.app.models.Usuario import Usuario
from tdservice.app.repository.parametro_sistema_repository import get_valor

router = APIRouter(prefix="/app-config", tags=["app-config"])


class AppConfigSchema(BaseModel):
    """Topes que la app respeta al dejar adjuntar fotos."""

    pedido_imagenes_max: int
    oferta_imagenes_max: int


@router.get(
    "",
    response_model=AppConfigSchema,
    status_code=status.HTTP_200_OK,
    summary="Configuración de la app",
    description=(
        "Valores de sistema que la app necesita conocer para armar sus "
        "formularios. El servidor los verifica igual: esto es para que la "
        "app avise antes y no después."
    ),
)
def obtener_app_config(
    db: Session = Depends(get_db),
    _: Usuario = Depends(get_current_user),
) -> AppConfigSchema:
    return AppConfigSchema(
        pedido_imagenes_max=int(get_valor(db, "pedido_imagenes_max", 10)),
        oferta_imagenes_max=int(get_valor(db, "oferta_imagenes_max", 5)),
    )
