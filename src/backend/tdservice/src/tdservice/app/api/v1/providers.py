from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.security import get_current_user
from tdservice.app.models import RolUsuarioEnum, Usuario
from tdservice.app.schemas.request.proveedor import (
    ProveedorCreateRequest,
    ProveedorUpdateRequest,
)
from tdservice.app.schemas.response.proveedor import (
    ProveedorPublicSchema,
    ProveedorSchema,
)
from tdservice.app.services.interfaces.proveedor_service import IProveedorService
from tdservice.app.services.proveedor_service import get_proveedor_service

router = APIRouter(prefix="/providers", tags=["providers"])


@router.post(
    "/",
    response_model=ProveedorSchema,
    status_code=status.HTTP_201_CREATED,
    summary="Crear perfil de proveedor",
    description="""
    Crea un nuevo perfil de proveedor para el usuario autenticado.
    
    **Validaciones:**
    - El usuario no debe tener ya un perfil de cliente o proveedor
    - Se valida el RUC
    - El RUC y la cédula deben ser únicos en el sistema
    
    **Campos inmutables después de la creación:**
    - ruc
    - cedula
    - codigo_proveedor (generado automáticamente)
    """,
)
def create_provider(
    proveedor_data: ProveedorCreateRequest,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    proveedor_service: IProveedorService = Depends(get_proveedor_service),
) -> ProveedorSchema:
    user_roles = [role.rol for role in current_user.roles if role.activo]
    if RolUsuarioEnum.PROVEEDOR not in user_roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Acceso denegado",
        )
    return proveedor_service.create_proveedor(db, proveedor_data, current_user.id)


@router.get(
    "/",
    response_model=ProveedorSchema,
    summary="Obtener mi perfil de proveedor",
    description="""
    Obtiene el perfil completo del proveedor del usuario autenticado.
    
    **Respuesta:**
    Incluye todos los datos del perfil, incluyendo datos sensibles como
    cedula, y los IDs de relaciones (telefono_ids, direccion_ids, local_ids).
    """,
)
def get_my_provider(
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    proveedor_service: IProveedorService = Depends(get_proveedor_service),
) -> ProveedorSchema:
    user_roles = [role.rol for role in current_user.roles if role.activo]
    if RolUsuarioEnum.PROVEEDOR not in user_roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Acceso denegado",
        )
    proveedor = proveedor_service.get_my_proveedor(db, current_user.id)
    proveedor.mi_local_operado_id = current_user.local_operado_id
    return proveedor


@router.get(
    "/{proveedor_id}",
    response_model=ProveedorPublicSchema,
    summary="Obtener perfil público de un proveedor",
    description="""
    Obtiene el perfil público de un proveedor por su ID.
    
    **Datos excluidos (sensibles):**
    - cedula
    - telefono_ids
    
    **Datos incluidos:**
    - Información general del perfil
    - ruc (no es sensible para proveedores)
    - direccion_ids
    - locales (objetos completos)
    - foto_perfil_id
    """,
)
def get_provider_public(
    proveedor_id: int,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    proveedor_service: IProveedorService = Depends(get_proveedor_service),
) -> ProveedorPublicSchema:
    return proveedor_service.get_proveedor_by_id(db, proveedor_id)


@router.put(
    "/{proveedor_id}",
    response_model=ProveedorSchema,
    summary="Actualizar mi perfil de proveedor",
    description="""
    Actualiza el perfil de proveedor del usuario autenticado.
    
    **Restricciones:**
    - Solo puede actualizar su propio perfil
    
    **Campos inmutables (no actualizables):**
    - ruc
    - cedula
    - codigo_proveedor
    
    **Campos actualizables:**
    - tipo_persona, nombre_comercial, razon_social
    - Datos del representante (nombres, apellidos, fecha_nacimiento, sexo)
    - fecha_inicio_actividad_comercial, vendedor_asignado
    """,
)
def update_provider(
    proveedor_id: int,
    proveedor_data: ProveedorUpdateRequest,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    proveedor_service: IProveedorService = Depends(get_proveedor_service),
) -> ProveedorSchema:
    user_roles = [role.rol for role in current_user.roles if role.activo]
    if RolUsuarioEnum.PROVEEDOR not in user_roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Acceso denegado",
        )
    return proveedor_service.update_proveedor(
        db, proveedor_id, proveedor_data, current_user.id
    )


@router.delete(
    "/{proveedor_id}",
    status_code=status.HTTP_204_NO_CONTENT,
    summary="Eliminar mi perfil de proveedor",
    description="""
    Elimina el perfil de proveedor del usuario autenticado.
    
    **Restricciones:**
    - Solo puede eliminar su propio perfil
    
    **Precaución:** Esta operación es irreversible y elimina permanentemente el perfil.
    """,
)
def delete_provider(
    proveedor_id: int,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    proveedor_service: IProveedorService = Depends(get_proveedor_service),
) -> None:
    user_roles = [role.rol for role in current_user.roles if role.activo]
    if RolUsuarioEnum.PROVEEDOR not in user_roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Acceso denegado",
        )
    proveedor_service.delete_proveedor(db, proveedor_id, current_user.id)

