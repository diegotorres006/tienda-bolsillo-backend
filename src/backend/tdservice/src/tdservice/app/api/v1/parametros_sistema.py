from fastapi import APIRouter, Depends, status
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.permissions import AccionCLAD
from tdservice.app.core.security import get_current_user, require_permission
from tdservice.app.models import Usuario
from tdservice.app.schemas.request.parametro_sistema import (
    ParametroSistemaUpsertRequest,
)
from tdservice.app.schemas.response.parametro_sistema import ParametroSistemaSchema
from tdservice.app.services.interfaces.parametro_sistema_service import (
    IParametroSistemaService,
)
from tdservice.app.services.parametro_sistema_service import (
    get_parametro_sistema_service,
)

router = APIRouter(prefix="/admin/parametros", tags=["Administración - Parámetros de Sistema"])


@router.get("", response_model=list[ParametroSistemaSchema])
def listar_parametros(
    db: Session = Depends(get_db),
    servicio: IParametroSistemaService = Depends(get_parametro_sistema_service),
    _: object = Depends(require_permission("configuracion_sistema", AccionCLAD.LISTAR)),
) -> list[ParametroSistemaSchema]:
    return servicio.listar(db)


@router.get("/{clave}", response_model=ParametroSistemaSchema)
def obtener_parametro(
    clave: str,
    db: Session = Depends(get_db),
    servicio: IParametroSistemaService = Depends(get_parametro_sistema_service),
    _: object = Depends(require_permission("configuracion_sistema", AccionCLAD.LISTAR)),
) -> ParametroSistemaSchema:
    return servicio.obtener(db, clave)


@router.post("/{clave}", response_model=ParametroSistemaSchema, status_code=status.HTTP_201_CREATED)
def crear_parametro(
    clave: str,
    data: ParametroSistemaUpsertRequest,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    servicio: IParametroSistemaService = Depends(get_parametro_sistema_service),
    _: object = Depends(require_permission("configuracion_sistema", AccionCLAD.CREAR)),
) -> ParametroSistemaSchema:
    return servicio.crear(db, clave, data, current_user.id)


@router.put("/{clave}", response_model=ParametroSistemaSchema)
def actualizar_parametro(
    clave: str,
    data: ParametroSistemaUpsertRequest,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    servicio: IParametroSistemaService = Depends(get_parametro_sistema_service),
    _: object = Depends(require_permission("configuracion_sistema", AccionCLAD.ACTUALIZAR)),
) -> ParametroSistemaSchema:
    return servicio.actualizar(db, clave, data, current_user.id)
