from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.security import get_current_user
from tdservice.app.models import RolUsuarioEnum, Usuario
from tdservice.app.schemas.response.cliente import (
    ClientePublicSchema,
    ClienteSchema,
)
from tdservice.app.services.cliente_service import get_cliente_service
from tdservice.app.services.interfaces.cliente_service import IClienteService

router = APIRouter(prefix="/customers", tags=["customers"])

# No hay POST / (crear) ni DELETE /{id} acá a propósito: el alta real de
# cliente es el registro atómico N0 (signup_service.register_customer,
# Usuario+Cliente en una sola transacción) y la baja real es
# DELETE /profile/account (AccountDeletionService, anonimiza y revoca
# sesión). Existió un par create/delete acá que nadie en la app llamaba y
# que, combinados, dejaban recrear el perfil autodeclarando tipo_persona/
# es_extranjero/tipo_identificacion/numero_identificacion sin documentos
# ni aprobación -- una puerta trasera al flujo de Nivel 1. Se eliminaron.


@router.get(
    "/",
    response_model=ClienteSchema,
    summary="Obtener mi perfil de cliente",
    description="""
    Obtiene el perfil completo del cliente del usuario autenticado.
    
    **Respuesta:**
    Incluye todos los datos del perfil, incluyendo datos sensibles como
    numero_identificacion, y los IDs de relaciones (telefono_ids, direccion_ids).
    """,
)
def get_my_customer(
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    cliente_service: IClienteService = Depends(get_cliente_service),
) -> ClienteSchema:
    user_roles = [role.rol for role in current_user.roles if role.activo]
    if RolUsuarioEnum.CLIENTE_FINAL not in user_roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Acceso denegado",
        )
    return cliente_service.get_my_cliente(db, current_user.id)


@router.get(
    "/{cliente_id}",
    response_model=ClientePublicSchema,
    summary="Obtener perfil público de un cliente",
    description="""
    Obtiene el perfil público de un cliente por su ID.
    
    **Datos excluidos (sensibles):**
    - numero_identificacion (cédula/pasaporte)
    - telefono_ids
    
    **Datos incluidos:**
    - Información general del perfil
    - direccion_ids
    - foto_perfil_id
    """,
)
def get_customer_public(
    cliente_id: int,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    cliente_service: IClienteService = Depends(get_cliente_service),
) -> ClientePublicSchema:
    return cliente_service.get_cliente_by_id(db, cliente_id)

# No hay PUT/PATCH /{cliente_id} acá a propósito: todos los datos de
# perfil (nombre, sexo, fecha de nacimiento, fecha de constitución) están
# respaldados por el documento que aprueba un admin en Nivel 1 y solo se
# cambian vía identity_update_service (POST /identity-updates/customer/{id}).
