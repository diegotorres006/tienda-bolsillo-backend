from abc import ABC, abstractmethod

from fastapi import BackgroundTasks
from sqlalchemy.orm import Session

from tdservice.app.schemas.request.cliente_direccion import (
    ClienteDireccionCreateRequest,
    ClienteDireccionUpdateRequest,
)
from tdservice.app.schemas.response.cliente_direccion import (
    ClienteDireccionesListResponse,
    ClienteDireccionSchema,
)


class IClientAddressService(ABC):
    @abstractmethod
    def create(
        self,
        db: Session,
        cliente_id: int,
        payload: ClienteDireccionCreateRequest,
        background_tasks: BackgroundTasks | None = None,
    ) -> ClienteDireccionSchema: ...

    @abstractmethod
    def list_by_client(self, db: Session, cliente_id: int) -> ClienteDireccionesListResponse: ...

    @abstractmethod
    def get_one(self, db: Session, cliente_id: int, address_id: int) -> ClienteDireccionSchema: ...

    @abstractmethod
    def update(
        self,
        db: Session,
        cliente_id: int,
        address_id: int,
        payload: ClienteDireccionUpdateRequest,
        background_tasks: BackgroundTasks | None = None,
    ) -> ClienteDireccionSchema: ...

    @abstractmethod
    def delete(self, db: Session, cliente_id: int, address_id: int) -> None: ...
