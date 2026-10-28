from abc import ABC, abstractmethod

from fastapi import BackgroundTasks
from sqlalchemy.orm import Session

from tdservice.app.schemas.request.direccion import (
    DireccionCreateSchema,
    DireccionUpdateRequest,
)
from tdservice.app.schemas.response.direccion import (
    DireccionSchema,
    PaginatedDireccionesResponse,
)


class IAddressService(ABC):
    @abstractmethod
    def create_address(self, db: Session, address_data: DireccionCreateSchema) -> DireccionSchema: ...

    @abstractmethod
    def get_address_by_id(self, db: Session, address_id: int) -> DireccionSchema: ...

    @abstractmethod
    def update_address(
        self,
        db: Session,
        address_id: int,
        address_data: DireccionUpdateRequest,
        background_tasks: BackgroundTasks | None = None,
    ) -> DireccionSchema: ...

    @abstractmethod
    def delete_address(self, db: Session, address_id: int) -> None: ...

    @abstractmethod
    def get_addresses_paginated(
        self,
        db: Session,
        page: int = 1,
        limit: int = 10,
        cliente_id: int | None = None,
        proveedor_id: int | None = None,
        local_proveedor_id: int | None = None,
        tipo_direccion: str | None = None,
        estado: str | None = None,
        es_principal: bool | None = None,
    ) -> PaginatedDireccionesResponse: ...
