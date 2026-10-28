
from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.security import get_current_user
from tdservice.app.models import RolUsuarioEnum, Usuario
from tdservice.app.models.Proveedor import LocalProveedor
from tdservice.app.repository.profile_repository import get_proveedor_by_usuario_id
from tdservice.app.repository.store_repository import (
    get_store_by_id as get_store_by_id_repo,
)
from tdservice.app.schemas.request.store import StoreCreateRequest, StoreUpdateRequest
from tdservice.app.schemas.request.store_member import (
    StoreMemberActivateRequest,
    StoreMemberInviteRequest,
)
from tdservice.app.schemas.request.traspaso import CadenaEscalamientoUpdateRequest
from tdservice.app.schemas.response.store import (
    PaginatedStoresResponse,
    StoreSchema,
)
from tdservice.app.schemas.response.store_member import (
    StoreMemberInvitationSchema,
    StoreMemberResetPasswordResponse,
    StoreMemberStatusSchema,
)
from tdservice.app.schemas.response.traspaso import CadenaEscalamientoSchema
from tdservice.app.services.interfaces.store_member_service import IStoreMemberService
from tdservice.app.services.interfaces.store_service import IStoreService
from tdservice.app.services.interfaces.traspaso_service import ITraspasoService
from tdservice.app.services.store_member_service import get_store_member_service
from tdservice.app.services.store_service import get_store_service
from tdservice.app.services.traspaso_service import get_traspaso_service

router = APIRouter(prefix="/stores", tags=["stores"])


def validate_store_permissions(
    db: Session,
    current_user: Usuario,
    proveedor_id: int | None = None,
) -> int:
    """
    Valida los permisos del usuario y retorna el proveedor_id permitido.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        current_user (Usuario): Usuario autenticado
        proveedor_id (int | None): ID de proveedor solicitado

    Returns:
        int: proveedor_id del usuario autenticado

    Raises:
        HTTPException: Si el usuario no tiene permisos o no es PROVEEDOR
    """
    user_roles = [role.rol for role in current_user.roles if role.activo]

    if RolUsuarioEnum.PROVEEDOR not in user_roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Rol no autorizado para gestionar stores",
        )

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

    return proveedor.id


def validate_store_read_permissions(
    db: Session,
    current_user: Usuario,
    proveedor_id: int | None = None,
) -> int:
    """Como `validate_store_permissions`, pero también admite cuentas
    delegadas de sucursal (Fase 2 / HU-2a) para operaciones de solo
    lectura -- un miembro necesita ver los demás locales de su red para
    elegir un destino de traspaso (Fase 4), aunque no pueda gestionarlos.
    """
    user_roles = [role.rol for role in current_user.roles if role.activo]

    if RolUsuarioEnum.PROVEEDOR not in user_roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Rol no autorizado para gestionar stores",
        )

    proveedor = current_user.proveedor_operado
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

    return proveedor.id


def validate_store_ownership(
    db: Session, current_user: Usuario, store: LocalProveedor
) -> None:
    """
    Valida que el usuario actual tenga permisos para acceder a un store específico.

    Args:
        db (Session): Sesión activa de SQLAlchemy
        current_user (Usuario): Usuario autenticado
        store (LocalProveedor): Store a validar

    Raises:
        HTTPException: Si el usuario no tiene permisos para el store
    """
    validate_store_permissions(db, current_user, store.proveedor_id)


@router.post(
    "/",
    response_model=StoreSchema,
    status_code=status.HTTP_201_CREATED,
    summary="Crear store",
    description="""
    Crea un nuevo store asociado a un proveedor.
    
    **Permisos:**
    - Solo PROVEEDOR puede crear stores
    - El proveedor_id se infiere del usuario autenticado
    
    **Validaciones:**
    - Si tipo_local es SUCURSAL, matriz_id es obligatorio
    - La matriz debe existir y pertenecer al mismo proveedor
    - La matriz debe ser de tipo MATRIZ
    - El código del store se genera automáticamente
    """,
)
def create_store(
    store_data: StoreCreateRequest,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    store_service: IStoreService = Depends(get_store_service),
) -> StoreSchema:
    proveedor_id = validate_store_permissions(db, current_user)

    return store_service.create_store(db, proveedor_id, store_data)


@router.get(
    "/",
    response_model=PaginatedStoresResponse,
    summary="Listar stores",
    description="""
    Lista stores con filtros basados en el rol del usuario.
    
    **Permisos:**
    - Solo PROVEEDOR puede ver stores
    - Los proveedores solo ven sus propios stores
    
    **Filtros disponibles:**
    - proveedor_id: Filtrar por proveedor (solo el propio)
    - matriz_id: Filtrar por matriz
    - tipo_local: Filtrar por tipo de local (MATRIZ/SUCURSAL)
    - estado: Filtrar por estado (ACTIVO, INACTIVO, etc.)
    - activo_recibir_solicitudes: Filtrar por estado de recepción de solicitudes
    """,
)
def get_stores(
    page: int = Query(1, ge=1, description="Número de página"),
    limit: int = Query(10, ge=1, le=100, description="Resultados por página"),
    proveedor_id: int | None = Query(
        None, description="Filtrar por ID de proveedor"
    ),
    matriz_id: int | None = Query(None, description="Filtrar por ID de matriz"),
    tipo_local: str | None = Query(None, description="Filtrar por tipo de local"),
    estado: str | None = Query(None, description="Filtrar por estado"),
    activo_recibir_solicitudes: bool | None = Query(
        None, description="Filtrar por activo_recibir_solicitudes"
    ),
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    store_service: IStoreService = Depends(get_store_service),
) -> PaginatedStoresResponse:
    filtered_proveedor_id = validate_store_read_permissions(db, current_user, proveedor_id)

    return store_service.get_stores_paginated(
        db,
        page,
        limit,
        proveedor_id=filtered_proveedor_id,
        matriz_id=matriz_id,
        tipo_local=tipo_local,
        estado=estado,
        activo_recibir_solicitudes=activo_recibir_solicitudes,
    )


# ─── Cadena de escalamiento de traspasos (Fase 4 / HU-2c) ───────────────────
# IMPORTANTE: debe registrarse antes de "/{store_id}" -- FastAPI/Starlette
# matchean por orden de declaración, y "/{store_id}" con str por defecto
# capturaría "escalation-chain" como store_id (y fallaría en 422 al validar
# el int) antes de llegar nunca a estas rutas si quedaran después.


@router.get(
    "/escalation-chain",
    response_model=list[CadenaEscalamientoSchema],
    summary="Orden de la cadena de escalamiento de traspasos",
    description="""
    Si el dueño no configuró un orden propio, se deriva uno por defecto:
    alta de las sucursales, matriz al final. Solo el dueño del proveedor
    puede consultarlo.
    """,
)
def get_escalation_chain(
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    traspaso_service: ITraspasoService = Depends(get_traspaso_service),
) -> list[CadenaEscalamientoSchema]:
    proveedor_id = validate_store_permissions(db, current_user)
    return traspaso_service.get_cadena(db, proveedor_id)


@router.put(
    "/escalation-chain",
    response_model=list[CadenaEscalamientoSchema],
    summary="Reordenar la cadena de escalamiento de traspasos",
    description="""
    Reemplaza el orden completo. Los locales que no se incluyan quedan al
    final (sucursales antes que matriz), nunca inalcanzables para el
    escalamiento. Solo el dueño del proveedor puede editarlo.
    """,
)
def update_escalation_chain(
    chain_data: CadenaEscalamientoUpdateRequest,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    traspaso_service: ITraspasoService = Depends(get_traspaso_service),
) -> list[CadenaEscalamientoSchema]:
    proveedor_id = validate_store_permissions(db, current_user)
    return traspaso_service.set_cadena(db, proveedor_id, chain_data.local_ids)


@router.get(
    "/{store_id}",
    response_model=StoreSchema,
    summary="Obtener store por ID",
    description="""
    Obtiene los detalles de un store específico por su ID.
    
    **Permisos:**
    - Solo PROVEEDOR puede acceder a stores
    - Los proveedores solo pueden acceder a sus propios stores
    """,
)
def get_store_endpoint(
    store_id: int,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    store_service: IStoreService = Depends(get_store_service),
) -> StoreSchema:
    store = get_store_by_id_repo(db, store_id)
    if not store:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Store no encontrado",
        )

    validate_store_ownership(db, current_user, store)

    return store_service.get_store_by_id(db, store_id)


@router.put(
    "/{store_id}",
    response_model=StoreSchema,
    summary="Actualizar store",
    description="""
    Actualiza los datos de un store existente.
    
    **Permisos:**
    - Solo PROVEEDOR puede actualizar stores
    - Los proveedores solo pueden actualizar sus propios stores
    
    **Validaciones:**
    - Se valida la relación matriz/sucursal si se actualizan campos relevantes
    - No se puede convertir una MATRIZ en SUCURSAL si tiene sucursales
    - No se puede cambiar el proveedor_id (inmutable)
    
    **Campos actualizables:**
    - matriz_id: Cambiar la matriz asociada
    - tipo_local: Cambiar el tipo de local
    - nombre_local: Cambiar el nombre del local
    - activo_recibir_solicitudes: Cambiar estado de recepción de solicitudes
    - estado: Cambiar estado (ACTIVO/INACTIVO/etc.)
    """,
)
def update_store(
    store_id: int,
    store_data: StoreUpdateRequest,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    store_service: IStoreService = Depends(get_store_service),
) -> StoreSchema:
    store = get_store_by_id_repo(db, store_id)
    if not store:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Store no encontrado",
        )

    validate_store_ownership(db, current_user, store)

    return store_service.update_store(db, store_id, store_data)


@router.delete(
    "/{store_id}",
    status_code=status.HTTP_204_NO_CONTENT,
    summary="Eliminar store",
    description="""
    Elimina permanentemente un store del sistema.
    
    **Permisos:**
    - Solo PROVEEDOR puede eliminar stores
    - Los proveedores solo pueden eliminar sus propios stores
    
    **Validaciones:**
    - No se puede eliminar una MATRIZ si tiene sucursales asociadas
    - No se puede eliminar un store si tiene ofertas activas
    
    **Precaución:** Esta operación es irreversible y elimina permanentemente el store.
    """,
)
def delete_store(
    store_id: int,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    store_service: IStoreService = Depends(get_store_service),
) -> None:
    store = get_store_by_id_repo(db, store_id)
    if not store:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Store no encontrado",
        )

    validate_store_ownership(db, current_user, store)

    store_service.delete_store(db, store_id)


# ─── Cuentas delegadas por sucursal (Fase 2 / HU-2a) ────────────────────────
# "Dueño + miembros invitados", no gestión de empleados/RRHH: el dueño
# invita explícitamente a cada local, nunca hay autoregistro de un miembro.


@router.get(
    "/{store_id}/members",
    response_model=StoreMemberStatusSchema,
    summary="Estado de la cuenta delegada de un local",
    description="Solo el dueño del proveedor puede consultarlo.",
)
def get_store_member_status(
    store_id: int,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    store_member_service: IStoreMemberService = Depends(get_store_member_service),
) -> StoreMemberStatusSchema:
    store = get_store_by_id_repo(db, store_id)
    if not store:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Store no encontrado")

    validate_store_ownership(db, current_user, store)

    return store_member_service.get_status(db, store)


@router.post(
    "/{store_id}/members/invite",
    response_model=StoreMemberInvitationSchema,
    status_code=status.HTTP_201_CREATED,
    summary="Invitar a alguien a operar un local con su propia cuenta",
    description="""
    Solo el dueño del proveedor puede invitar. Un local admite una sola
    invitación viva a la vez -- reenviar reemplaza la anterior.
    """,
)
def invite_store_member(
    store_id: int,
    invite_data: StoreMemberInviteRequest,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    store_member_service: IStoreMemberService = Depends(get_store_member_service),
) -> StoreMemberInvitationSchema:
    store = get_store_by_id_repo(db, store_id)
    if not store:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Store no encontrado")

    validate_store_ownership(db, current_user, store)

    return store_member_service.invite_member(
        db, store, invite_data.email, current_user
    )


@router.delete(
    "/{store_id}/members",
    status_code=status.HTTP_204_NO_CONTENT,
    summary="Revocar el acceso de la cuenta delegada de un local",
    description="""
    Invalida la sesión de inmediato (no espera a que venza el token) y
    desregistra sus dispositivos para dejar de recibir pushes de pedidos
    que ya no puede atender. Solo el dueño del proveedor puede revocar.
    """,
)
def revoke_store_member(
    store_id: int,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    store_member_service: IStoreMemberService = Depends(get_store_member_service),
) -> None:
    store = get_store_by_id_repo(db, store_id)
    if not store:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Store no encontrado")

    validate_store_ownership(db, current_user, store)

    store_member_service.revoke_member(db, store)


@router.post(
    "/{store_id}/members/reset-password",
    response_model=StoreMemberResetPasswordResponse,
    summary="Generar un código de restablecimiento para el operador del local",
    description="""
    Pensado para negocios donde el operador no revisa activamente un correo
    propio: el dueño recibe el código y se lo comparte por el canal que
    prefiera (WhatsApp, en persona). Invalida la sesión activa del operador.
    Solo el dueño del proveedor puede generarlo.
    """,
)
def reset_store_member_password(
    store_id: int,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    store_member_service: IStoreMemberService = Depends(get_store_member_service),
) -> StoreMemberResetPasswordResponse:
    store = get_store_by_id_repo(db, store_id)
    if not store:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Store no encontrado")

    validate_store_ownership(db, current_user, store)

    return store_member_service.reset_member_password(db, store)


@router.post(
    "/members/activate",
    status_code=status.HTTP_204_NO_CONTENT,
    summary="Activar una invitación de sucursal",
    description="""
    Endpoint público (sin sesión): quien recibió el link de invitación aún
    no tiene cuenta. Crea la cuenta delegada del local con la contraseña
    provista.
    """,
)
def activate_store_member(
    activate_data: StoreMemberActivateRequest,
    db: Session = Depends(get_db),
    store_member_service: IStoreMemberService = Depends(get_store_member_service),
) -> None:
    store_member_service.activate_member(
        db,
        token=activate_data.token,
        password=activate_data.password,
        acepta_terminos=activate_data.acepta_terminos,
        acepta_uso_datos=activate_data.acepta_uso_datos,
    )
