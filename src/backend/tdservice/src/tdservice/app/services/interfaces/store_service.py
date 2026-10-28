from abc import ABC, abstractmethod

from sqlalchemy.orm import Session

from tdservice.app.schemas.request.store import StoreCreateRequest, StoreUpdateRequest
from tdservice.app.schemas.response.store import PaginatedStoresResponse, StoreSchema


class IStoreService(ABC):
    @abstractmethod
    def create_store(
        self, db: Session, proveedor_id: int, store_data: StoreCreateRequest
    ) -> StoreSchema: ...

    @abstractmethod
    def get_store_by_id(self, db: Session, store_id: int) -> StoreSchema: ...

    @abstractmethod
    def update_store(
        self, db: Session, store_id: int, store_data: StoreUpdateRequest
    ) -> StoreSchema: ...

    @abstractmethod
    def delete_store(self, db: Session, store_id: int) -> None: ...

    @abstractmethod
    def get_stores_paginated(
        self,
        db: Session,
        page: int = 1,
        limit: int = 10,
        proveedor_id: int | None = None,
        matriz_id: int | None = None,
        tipo_local: str | None = None,
        estado: str | None = None,
        activo_recibir_solicitudes: bool | None = None,
    ) -> PaginatedStoresResponse: ...
