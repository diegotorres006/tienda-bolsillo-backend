from abc import ABC, abstractmethod

from sqlalchemy.orm import Session

from tdservice.app.schemas.request.telefono import (
    TelefonoCreateSchema,
    TelefonoUpdateRequest,
)
from tdservice.app.schemas.response.telefono import (
    PaginatedTelefonosResponse,
    TelefonoSchema,
)


class IPhoneService(ABC):
    @abstractmethod
    def create_phone(self, db: Session, phone_data: TelefonoCreateSchema) -> TelefonoSchema: ...

    @abstractmethod
    def get_phone_by_id(self, db: Session, phone_id: int) -> TelefonoSchema: ...

    @abstractmethod
    def update_phone(
        self, db: Session, phone_id: int, phone_data: TelefonoUpdateRequest
    ) -> TelefonoSchema: ...

    @abstractmethod
    def delete_phone(self, db: Session, phone_id: int) -> None: ...

    @abstractmethod
    def get_phones_paginated(
        self,
        db: Session,
        page: int = 1,
        limit: int = 10,
        cliente_id: int | None = None,
        proveedor_id: int | None = None,
        local_proveedor_id: int | None = None,
        tipo_telefono: str | None = None,
        estado: str | None = None,
        verificado: bool | None = None,
    ) -> PaginatedTelefonosResponse: ...
