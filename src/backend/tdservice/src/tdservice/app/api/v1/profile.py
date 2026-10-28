from fastapi import APIRouter, Depends, HTTPException, Response, status
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.security import get_current_user
from tdservice.app.models import RolUsuarioEnum, Usuario
from tdservice.app.schemas.request.imagen import (
    ImagenCreateRequest,
    ImagenUpdateRequest,
)
from tdservice.app.schemas.response.imagen import ImagenIdSchema
from tdservice.app.services.account_deletion_service import get_account_deletion_service
from tdservice.app.services.account_suspension_service import (
    get_account_suspension_service,
)
from tdservice.app.services.interfaces.account_deletion_service import (
    IAccountDeletionService,
)
from tdservice.app.services.interfaces.account_suspension_service import (
    IAccountSuspensionService,
)
from tdservice.app.services.interfaces.profile_service import IProfileService
from tdservice.app.services.profile_service import get_profile_service

router = APIRouter(prefix="/profile", tags=["profile"])


@router.post(
    "/client/image",
    response_model=ImagenIdSchema,
    status_code=status.HTTP_201_CREATED,
    summary="Crear imagen de perfil de cliente",
    description="""
    Crea una nueva imagen de perfil para el cliente autenticado.
    """,
)
def create_client_profile_image(
    data: ImagenCreateRequest,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    profile_service: IProfileService = Depends(get_profile_service),
) -> ImagenIdSchema:
    user_roles = [role.rol for role in current_user.roles if role.activo]
    if RolUsuarioEnum.CLIENTE_FINAL not in user_roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Acceso denegado",
        )
    return profile_service.create_client_profile_image(db, current_user, data)


@router.put(
    "/client/image",
    response_model=ImagenIdSchema,
    status_code=status.HTTP_200_OK,
    summary="Actualizar imagen de perfil de cliente",
    description="""
    Actualiza la imagen de perfil existente del cliente autenticado.
    """,
)
def update_client_profile_image(
    data: ImagenUpdateRequest,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    profile_service: IProfileService = Depends(get_profile_service),
) -> ImagenIdSchema:
    user_roles = [role.rol for role in current_user.roles if role.activo]
    if RolUsuarioEnum.CLIENTE_FINAL not in user_roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Acceso denegado",
        )
    return profile_service.update_client_profile_image(db, current_user, data)


@router.post(
    "/provider/image",
    response_model=ImagenIdSchema,
    status_code=status.HTTP_201_CREATED,
    summary="Crear imagen de perfil de proveedor",
    description="""
    Crea una nueva imagen de perfil para el proveedor autenticado.
    """,
)
def create_provider_profile_image(
    data: ImagenCreateRequest,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    profile_service: IProfileService = Depends(get_profile_service),
) -> ImagenIdSchema:
    user_roles = [role.rol for role in current_user.roles if role.activo]
    if RolUsuarioEnum.PROVEEDOR not in user_roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Acceso denegado",
        )
    return profile_service.create_provider_profile_image(db, current_user, data)


@router.put(
    "/provider/image",
    response_model=ImagenIdSchema,
    status_code=status.HTTP_200_OK,
    summary="Actualizar imagen de perfil de proveedor",
    description="""
    Actualiza la imagen de perfil existente del proveedor autenticado.
    """,
)
def update_provider_profile_image(
    data: ImagenUpdateRequest,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    profile_service: IProfileService = Depends(get_profile_service),
) -> ImagenIdSchema:
    user_roles = [role.rol for role in current_user.roles if role.activo]
    if RolUsuarioEnum.PROVEEDOR not in user_roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Acceso denegado",
        )
    return profile_service.update_provider_profile_image(db, current_user, data)


@router.delete(
    "/account",
    status_code=status.HTTP_204_NO_CONTENT,
    summary="Eliminar cuenta de usuario",
    description="""
    Elimina (soft delete) la cuenta del usuario autenticado y anonimiza sus datos personales (PII).

    **Precondiciones — se rechaza con 409 si:**
    - Tiene transacciones en estado PENDIENTE como cliente o proveedor.
    - Tiene una entrega en curso (como cliente o como proveedor).
    - Tiene ofertas ya adjudicadas (RESERVADA / ACEPTADA / EN_PROCESO) como
      proveedor: un cliente ya las eligió y está pagando/cobrando.

    **Acciones que se ejecutan:**
    - Pedidos activos como cliente y ofertas todavía sin adjudicar (ACTIVO /
      EN_ESPERA) como proveedor se cancelan automáticamente — no hace falta
      cerrarlos uno por uno antes de eliminar la cuenta. Las contrapartes
      afectadas reciben un aviso agrupado (uno por persona, no uno por ítem).
    - Estado del usuario → INACTIVO.
    - Email → `eliminado_{id}@deleted.com`, número dactilar → null.
    - Nombres en perfil de cliente/proveedor → null.
    - Todos los refresh tokens revocados.
    - Todos los tokens de reset de contraseña invalidados.
    - Todos los dispositivos FCM eliminados.
    - Contraseña reemplazada por un hash aleatorio inutilizable.
    """,
)
def delete_account(
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    account_deletion_service: IAccountDeletionService = Depends(get_account_deletion_service),
) -> Response:
    account_deletion_service.delete_account(db, current_user)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.post(
    "/account/suspend",
    status_code=status.HTTP_204_NO_CONTENT,
    summary="Suspender cuenta de usuario",
    description="""
    Pausa la cuenta del usuario autenticado. A diferencia de eliminar, es
    reversible y no destruye ni anonimiza ningún dato.

    **Precondiciones — se rechaza con 409 si** (las mismas que eliminar, porque
    pausar a mitad de una entrega deja a la contraparte igual de bloqueada):
    - Tiene transacciones en estado PENDIENTE como cliente o proveedor.
    - Tiene una entrega en curso.
    - Tiene ofertas ya adjudicadas (RESERVADA / ACEPTADA / EN_PROCESO) como proveedor.

    **Acciones que se ejecutan:**
    - Pedidos activos como cliente y ofertas todavía sin adjudicar (ACTIVO /
      EN_ESPERA) como proveedor se cancelan automáticamente, con el mismo
      aviso agrupado a las contrapartes que en la eliminación.
    - Estado del usuario → SUSPENDIDO_VOLUNTARIO, con `fecha_suspension`.
    - Todos los refresh tokens revocados y dispositivos FCM eliminados.
    - Email, contraseña, nombres, cédula, nivel de registro e historial: **intactos**.

    **Para retomarla** basta con iniciar sesión con las credenciales de siempre:
    el login reactiva la cuenta en el mismo request.
    """,
)
def suspend_account(
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    account_suspension_service: IAccountSuspensionService = Depends(
        get_account_suspension_service
    ),
) -> Response:
    account_suspension_service.suspend_account(db, current_user)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
