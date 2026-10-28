
from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, Query, status
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.security import get_current_user
from tdservice.app.models import RolUsuarioEnum, Usuario
from tdservice.app.models.Direccion import Direccion
from tdservice.app.models.Proveedor import LocalProveedor
from tdservice.app.repository.address_repository import (
    get_address_by_id as get_address_by_id_repo,
)
from tdservice.app.repository.profile_repository import (
    get_cliente_by_usuario_id,
    get_proveedor_by_usuario_id,
)
from tdservice.app.schemas.request.direccion import (
    DireccionCreateSchema,
    DireccionUpdateRequest,
)
from tdservice.app.schemas.response.direccion import (
    DireccionSchema,
    PaginatedDireccionesResponse,
)
from tdservice.app.services.address_service import get_address_service
from tdservice.app.services.interfaces.address_service import IAddressService

router = APIRouter(prefix="/addresses", tags=["addresses"])


def validate_address_permissions(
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
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Proveedor no encontrado",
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

        # Si se especifica un local concreto, filtrar solo por ese local
        # (las direcciones de locales tienen proveedor_id=NULL, usar AND daría 0 filas)
        if local_proveedor_id:
            return None, None, local_proveedor_id

        filtered_proveedor_id = proveedor_id or proveedor.id
        return None, filtered_proveedor_id, None

    else:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Rol no autorizado para gestionar direcciones",
        )


def validate_address_ownership(
    db: Session, current_user: Usuario, address: Direccion
) -> None:
    """
    Valida que el usuario actual tenga permisos para acceder a una dirección específica.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        current_user (Usuario): Usuario autenticado
        address (Direccion): Dirección a validar

    Raises:
        HTTPException: Si el usuario no tiene permisos para la dirección
    """
    validate_address_permissions(
        db,
        current_user,
        address.cliente_id,
        address.proveedor_id,
        address.local_proveedor_id,
    )


@router.post(
    "/",
    response_model=DireccionSchema,
    status_code=status.HTTP_201_CREATED,
    summary="Crear dirección",
    description="""
    Crea una nueva dirección asociada a un cliente, proveedor o local de proveedor.
    
    **Permisos:**
    - Clientes: Solo pueden crear direcciones para su propio perfil (cliente_id)
    - Proveedores: Pueden crear direcciones para su perfil (proveedor_id) o sus locales (local_proveedor_id)
    
    **Validaciones:**
    - Se valida la jerarquía geográfica (provincia -> cantón -> parroquia)
    - Si se marca como principal, se desactivan otras direcciones principales del mismo propietario
    """,
)
def create_address(
    address_data: DireccionCreateSchema,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    address_service: IAddressService = Depends(get_address_service),
) -> DireccionSchema:
    validate_address_permissions(
        db,
        current_user,
        address_data.cliente_id,
        address_data.proveedor_id,
        address_data.local_proveedor_id,
    )

    return address_service.create_address(db, address_data)


@router.get(
    "/",
    response_model=PaginatedDireccionesResponse,
    summary="Listar direcciones",
    description="""
    Lista direcciones con filtros basados en el rol del usuario.
    
    **Permisos:**
    - Clientes: Solo ven sus propias direcciones
    - Proveedores: Ven sus direcciones y las de todos sus locales
    
    **Filtros disponibles:**
    - cliente_id: Filtrar por cliente (solo admin)
    - proveedor_id: Filtrar por proveedor
    - local_proveedor_id: Filtrar por local específico
    - tipo_direccion: Filtrar por tipo de dirección
    - estado: Filtrar por estado (ACTIVO, INACTIVO, etc.)
    - es_principal: Filtrar por dirección principal
    """,
)
def get_addresses(
    page: int = Query(1, ge=1, description="Número de página"),
    limit: int = Query(10, ge=1, le=100, description="Resultados por página"),
    cliente_id: int | None = Query(None, description="Filtrar por ID de cliente"),
    proveedor_id: int | None = Query(
        None, description="Filtrar por ID de proveedor"
    ),
    local_proveedor_id: int | None = Query(
        None, description="Filtrar por ID de local"
    ),
    tipo_direccion: str | None = Query(
        None, description="Filtrar por tipo de dirección"
    ),
    estado: str | None = Query(None, description="Filtrar por estado"),
    es_principal: bool | None = Query(
        None, description="Filtrar por dirección principal"
    ),
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    address_service: IAddressService = Depends(get_address_service),
) -> PaginatedDireccionesResponse:
    filtered_cliente_id, filtered_proveedor_id, filtered_local_id = (
        validate_address_permissions(
            db, current_user, cliente_id, proveedor_id, local_proveedor_id
        )
    )

    return address_service.get_addresses_paginated(
        db,
        page,
        limit,
        cliente_id=filtered_cliente_id,
        proveedor_id=filtered_proveedor_id,
        local_proveedor_id=filtered_local_id,
        tipo_direccion=tipo_direccion,
        estado=estado,
        es_principal=es_principal,
    )


@router.get(
    "/{address_id}",
    response_model=DireccionSchema,
    summary="Obtener dirección por ID",
    description="""
    Obtiene los detalles de una dirección específica por su ID.
    
    **Permisos:**
    - Clientes: Solo pueden acceder a sus propias direcciones
    - Proveedores: Pueden acceder a sus direcciones y las de sus locales
    """,
)
def get_address_endpoint(
    address_id: int,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    address_service: IAddressService = Depends(get_address_service),
) -> DireccionSchema:
    address = get_address_by_id_repo(db, address_id)
    if not address:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Dirección no encontrada",
        )

    validate_address_ownership(db, current_user, address)

    return address_service.get_address_by_id(db, address_id)


@router.put(
    "/{address_id}",
    response_model=DireccionSchema,
    summary="Actualizar dirección",
    description="""
    Actualiza los datos de una dirección existente.
    
    **Permisos:**
    - Clientes: Solo pueden actualizar sus propias direcciones
    - Proveedores: Pueden actualizar sus direcciones y las de sus locales
    
    **Validaciones:**
    - Se valida la jerarquía geográfica si se actualizan campos geográficos
    - Si se marca como principal, se desactivan otras direcciones principales del mismo propietario
    
    **Campos actualizables:**
    - Todos los campos de la dirección pueden ser actualizados
    - estado: Cambiar estado (ACTIVO/INACTIVO/etc.)
    """,
)
def update_address(
    address_id: int,
    address_data: DireccionUpdateRequest,
    background_tasks: BackgroundTasks,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    address_service: IAddressService = Depends(get_address_service),
) -> DireccionSchema:
    address = get_address_by_id_repo(db, address_id)
    if not address:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Dirección no encontrada",
        )

    validate_address_ownership(db, current_user, address)

    # validate_address_ownership solo valida el dueño ACTUAL del registro.
    # Sin este segundo chequeo sobre los valores NUEVOS del payload, un
    # proveedor autenticado podría editar una dirección propia enviando
    # proveedor_id/local_proveedor_id de OTRO proveedor y reasignársela
    # (IDOR vía el campo de reasignación, no vía address_id).
    validate_address_permissions(
        db,
        current_user,
        address_data.cliente_id,
        address_data.proveedor_id,
        address_data.local_proveedor_id,
    )

    return address_service.update_address(db, address_id, address_data, background_tasks)


@router.delete(
    "/{address_id}",
    status_code=status.HTTP_204_NO_CONTENT,
    summary="Eliminar dirección",
    description="""
    Elimina permanentemente una dirección del sistema.
    
    **Permisos:**
    - Clientes: Solo pueden eliminar sus propias direcciones
    - Proveedores: Pueden eliminar sus direcciones y las de sus locales
    
    **Precaución:** Esta operación es irreversible y elimina permanentemente la dirección.
    """,
)
def delete_address(
    address_id: int,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    address_service: IAddressService = Depends(get_address_service),
) -> None:
    address = get_address_by_id_repo(db, address_id)
    if not address:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Dirección no encontrada",
        )

    validate_address_ownership(db, current_user, address)

    address_service.delete_address(db, address_id)
