
from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.security import get_current_user
from tdservice.app.models import RolUsuarioEnum, Usuario
from tdservice.app.models.Proveedor import LocalProveedor
from tdservice.app.models.Telefono import Telefono
from tdservice.app.repository.phone_repository import (
    get_phone_by_id as get_phone_by_id_repo,
)
from tdservice.app.repository.profile_repository import (
    get_cliente_by_usuario_id,
    get_proveedor_by_usuario_id,
)
from tdservice.app.schemas.request.telefono import (
    TelefonoCreateSchema,
    TelefonoUpdateRequest,
)
from tdservice.app.schemas.response.telefono import (
    PaginatedTelefonosResponse,
    TelefonoSchema,
)
from tdservice.app.services.interfaces.phone_service import IPhoneService
from tdservice.app.services.phone_service import get_phone_service

router = APIRouter(prefix="/phones", tags=["phones"])


def validate_phone_permissions(
    db: Session,
    current_user: Usuario,
    cliente_id: int | None = None,
    proveedor_id: int | None = None,
    local_proveedor_id: int | None = None,
) -> tuple[int | None, int | None, int | None]:
    """
    Valida los permisos del usuario y retorna los filtros permitidos.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        current_user (Usuario): Usuario autenticado
        cliente_id (int | None): ID de cliente solicitado
        proveedor_id (int | None): ID de proveedor solicitado
        local_proveedor_id (int | None): ID de local solicitado

    Returns:
        tuple[int | None, int | None, int | None]:
            (filtered_cliente_id, filtered_proveedor_id, filtered_local_id)

    Raises:
        HTTPException: Si el usuario no tiene permisos para los filtros solicitados
    """
    user_roles = [role.rol for role in current_user.roles if role.activo]

    if RolUsuarioEnum.CLIENTE_FINAL in user_roles:
        cliente = get_cliente_by_usuario_id(db, current_user.id)
        if not cliente:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND, detail="Cliente no encontrado"
            )

        if cliente_id and cliente_id != cliente.id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Acceso denegado",
            )

        if proveedor_id or local_proveedor_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Acceso denegado",
            )

        return cliente.id, None, None

    elif RolUsuarioEnum.PROVEEDOR in user_roles:
        proveedor = get_proveedor_by_usuario_id(db, current_user.id)
        if not proveedor:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND, detail="Proveedor no encontrado"
            )

        if proveedor_id and proveedor_id != proveedor.id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Acceso denegado",
            )

        if local_proveedor_id:
            local = (
                db.query(LocalProveedor)
                .filter(
                    LocalProveedor.id == local_proveedor_id,
                    LocalProveedor.proveedor_id == proveedor.id,
                )
                .first()
            )
            if not local:
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="El local no pertenece al proveedor",
                )

        filtered_proveedor_id = proveedor_id or proveedor.id
        return None, filtered_proveedor_id, local_proveedor_id

    else:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Rol no autorizado para gestionar teléfonos",
        )


def validate_phone_ownership(
    db: Session, current_user: Usuario, phone: Telefono
) -> None:
    """
    Valida que el usuario actual tenga permisos para acceder a un teléfono específico.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        current_user (Usuario): Usuario autenticado
        phone (Telefono): Teléfono a validar

    Raises:
        HTTPException: Si el usuario no tiene permisos para el teléfono
    """
    validate_phone_permissions(
        db, current_user, phone.cliente_id, phone.proveedor_id, phone.local_proveedor_id
    )


@router.post(
    "/",
    response_model=TelefonoSchema,
    status_code=status.HTTP_201_CREATED,
    summary="Crear teléfono",
    description="""
    Crea un nuevo teléfono asociado a un cliente, proveedor o local de proveedor.
    
    **Permisos:**
    - Clientes: Solo pueden crear teléfonos para su propio perfil (cliente_id)
    - Proveedores: Pueden crear teléfonos para su perfil (proveedor_id) o sus locales (local_proveedor_id)
    """,
)
def create_phone(
    phone_data: TelefonoCreateSchema,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    phone_service: IPhoneService = Depends(get_phone_service),
) -> TelefonoSchema:
    validate_phone_permissions(
        db,
        current_user,
        phone_data.cliente_id,
        phone_data.proveedor_id,
        phone_data.local_proveedor_id,
    )

    return phone_service.create_phone(db, phone_data)


@router.get(
    "/",
    response_model=PaginatedTelefonosResponse,
    summary="Listar teléfonos",
    description="""
    Lista teléfonos con filtros basados en el rol del usuario.
    
    **Permisos:**
    - Clientes: Solo ven sus propios teléfonos
    - Proveedores: Ven sus teléfonos y los de todos sus locales
    
    **Filtros disponibles:**
    - cliente_id: Filtrar por cliente (solo admin)
    - proveedor_id: Filtrar por proveedor
    - local_proveedor_id: Filtrar por local específico
    - tipo_telefono: Filtrar por tipo de teléfono
    - estado: Filtrar por estado
    - verificado: Filtrar por estado de verificación
    """,
)
def get_phones(
    page: int = Query(1, ge=1, description="Número de página"),
    limit: int = Query(10, ge=1, le=100, description="Resultados por página"),
    cliente_id: int | None = Query(None, description="Filtrar por ID de cliente"),
    proveedor_id: int | None = Query(
        None, description="Filtrar por ID de proveedor"
    ),
    local_proveedor_id: int | None = Query(
        None, description="Filtrar por ID de local"
    ),
    tipo_telefono: str | None = Query(
        None, description="Filtrar por tipo de teléfono"
    ),
    estado: str | None = Query(None, description="Filtrar por estado"),
    verificado: bool | None = Query(None, description="Filtrar por verificación"),
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    phone_service: IPhoneService = Depends(get_phone_service),
) -> PaginatedTelefonosResponse:
    filtered_cliente_id, filtered_proveedor_id, filtered_local_id = (
        validate_phone_permissions(
            db, current_user, cliente_id, proveedor_id, local_proveedor_id
        )
    )

    return phone_service.get_phones_paginated(
        db,
        page,
        limit,
        cliente_id=filtered_cliente_id,
        proveedor_id=filtered_proveedor_id,
        local_proveedor_id=filtered_local_id,
        tipo_telefono=tipo_telefono,
        estado=estado,
        verificado=verificado,
    )


@router.get(
    "/{phone_id}",
    response_model=TelefonoSchema,
    summary="Obtener teléfono por ID",
    description="""
    Obtiene los detalles de un teléfono específico por su ID.
    
    **Permisos:**
    - Clientes: Solo pueden acceder a sus propios teléfonos
    - Proveedores: Pueden acceder a sus teléfonos y los de sus locales
    """,
)
def get_phone_endpoint(
    phone_id: int,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    phone_service: IPhoneService = Depends(get_phone_service),
) -> TelefonoSchema:
    phone = get_phone_by_id_repo(db, phone_id)
    if not phone:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND, detail="Teléfono no encontrado"
        )

    validate_phone_ownership(db, current_user, phone)

    return phone_service.get_phone_by_id(db, phone_id)


@router.put(
    "/{phone_id}",
    response_model=TelefonoSchema,
    summary="Actualizar teléfono",
    description="""
    Actualiza los datos de un teléfono existente.
    
    **Permisos:**
    - Clientes: Solo pueden actualizar sus propios teléfonos
    - Proveedores: Pueden actualizar sus teléfonos y los de sus locales
    
    **Campos actualizables:**
    - tipo_telefono: Cambiar el tipo de teléfono
    - numero: Cambiar el número telefónico
    - extension: Cambiar la extensión
    - verificado: Cambiar estado de verificación (auto-registra fecha)
    - estado: Cambiar estado (ACTIVO/INACTIVO/etc.)
    """,
)
def update_phone(
    phone_id: int,
    phone_data: TelefonoUpdateRequest,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    phone_service: IPhoneService = Depends(get_phone_service),
) -> TelefonoSchema:
    phone = get_phone_by_id_repo(db, phone_id)
    if not phone:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND, detail="Teléfono no encontrado"
        )

    validate_phone_ownership(db, current_user, phone)

    return phone_service.update_phone(db, phone_id, phone_data)


@router.delete(
    "/{phone_id}",
    status_code=status.HTTP_204_NO_CONTENT,
    summary="Eliminar teléfono",
    description="""
    Elimina permanentemente un teléfono del sistema.
    
    **Permisos:**
    - Clientes: Solo pueden eliminar sus propios teléfonos
    - Proveedores: Pueden eliminar sus teléfonos y los de sus locales
    
    **Precaución:** Esta operación es irreversible y elimina permanentemente el teléfono.
    """,
)
def delete_phone(
    phone_id: int,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    phone_service: IPhoneService = Depends(get_phone_service),
) -> None:
    phone = get_phone_by_id_repo(db, phone_id)
    if not phone:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND, detail="Teléfono no encontrado"
        )

    validate_phone_ownership(db, current_user, phone)

    phone_service.delete_phone(db, phone_id)
