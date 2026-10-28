from fastapi import APIRouter, BackgroundTasks, Depends, status
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.security import get_client, get_current_user
from tdservice.app.models import Usuario
from tdservice.app.schemas.request.cliente_direccion import (
    ClienteDireccionCreateRequest,
    ClienteDireccionUpdateRequest,
)
from tdservice.app.schemas.response.cliente_direccion import (
    ClienteDireccionesListResponse,
    ClienteDireccionSchema,
)
from tdservice.app.services.client_address_service import get_client_address_service
from tdservice.app.services.interfaces.client_address_service import (
    IClientAddressService,
)

router = APIRouter(prefix="/client-addresses", tags=["client-addresses"])


@router.post(
    "",
    response_model=ClienteDireccionSchema,
    status_code=status.HTTP_201_CREATED,
    summary="Guardar direccion del cliente",
)
def create_client_address(
    payload: ClienteDireccionCreateRequest,
    background_tasks: BackgroundTasks,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    client_address_service: IClientAddressService = Depends(get_client_address_service),
) -> ClienteDireccionSchema:
    cliente = get_client(db, current_user)
    return client_address_service.create(db, cliente.id, payload, background_tasks)


@router.get(
    "",
    response_model=ClienteDireccionesListResponse,
    summary="Listar direcciones guardadas del cliente",
)
def list_client_addresses(
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    client_address_service: IClientAddressService = Depends(get_client_address_service),
) -> ClienteDireccionesListResponse:
    cliente = get_client(db, current_user)
    return client_address_service.list_by_client(db, cliente.id)


@router.get(
    "/{address_id}",
    response_model=ClienteDireccionSchema,
    summary="Obtener direccion guardada por ID",
)
def get_client_address(
    address_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    client_address_service: IClientAddressService = Depends(get_client_address_service),
) -> ClienteDireccionSchema:
    cliente = get_client(db, current_user)
    return client_address_service.get_one(db, cliente.id, address_id)


@router.put(
    "/{address_id}",
    response_model=ClienteDireccionSchema,
    summary="Actualizar direccion guardada",
)
def update_client_address(
    address_id: int,
    payload: ClienteDireccionUpdateRequest,
    background_tasks: BackgroundTasks,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    client_address_service: IClientAddressService = Depends(get_client_address_service),
) -> ClienteDireccionSchema:
    cliente = get_client(db, current_user)
    return client_address_service.update(
        db, cliente.id, address_id, payload, background_tasks
    )


@router.delete(
    "/{address_id}",
    status_code=status.HTTP_204_NO_CONTENT,
    summary="Eliminar direccion guardada",
)
def delete_client_address(
    address_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    client_address_service: IClientAddressService = Depends(get_client_address_service),
) -> None:
    cliente = get_client(db, current_user)
    client_address_service.delete(db, cliente.id, address_id)
