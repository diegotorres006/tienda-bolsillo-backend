from abc import ABC, abstractmethod
from datetime import date

from fastapi import BackgroundTasks
from sqlalchemy.orm import Session

from tdservice.app.models.enums import EstadoTransaccionEnum
from tdservice.app.models.Transaccion import Transaccion
from tdservice.app.models.Usuario import Usuario
from tdservice.app.schemas.request.transaccion import (
    TransaccionCreateRequest,
    TransaccionUpdateRequest,
)
from tdservice.app.schemas.response.transaccion import PaginatedTransaccionResponse


class ITransaccionService(ABC):
    """Contrato del service de transacciones. El controller (router) depende
    de esta interfaz, no de `TransaccionService` directamente."""

    @abstractmethod
    def create(
        self,
        db: Session,
        data: TransaccionCreateRequest,
        current_user: Usuario,
        cliente_id: int,
        background_tasks: BackgroundTasks | None = None,
    ) -> Transaccion: ...

    @abstractmethod
    def update_by_client(
        self,
        db: Session,
        transaccion_id: int,
        data: TransaccionUpdateRequest,
        current_user: Usuario,
        cliente_id: int,
        background_tasks: BackgroundTasks | None = None,
    ) -> Transaccion: ...

    @abstractmethod
    def validar(
        self,
        db: Session,
        transaccion_id: int,
        current_user: Usuario,
        proveedor_id: int,
        motivo=None,
        nota: str | None = None,
        background_tasks: BackgroundTasks | None = None,
    ) -> Transaccion: ...

    @abstractmethod
    def anular(
        self,
        db: Session,
        transaccion_id: int,
        current_user: Usuario,
        proveedor_id: int,
    ) -> Transaccion: ...

    @abstractmethod
    def get_by_id(self, db: Session, transaccion_id: int) -> Transaccion: ...

    @abstractmethod
    def get_by_id_for_user(
        self, db: Session, transaccion_id: int, current_user: Usuario
    ) -> Transaccion: ...

    @abstractmethod
    def get_by_orden_for_user(
        self, db: Session, orden_id: int, current_user: Usuario
    ) -> Transaccion: ...

    @abstractmethod
    def es_vista_como_proveedor(
        self, db: Session, transaccion: Transaccion, current_user: Usuario
    ) -> bool: ...

    @abstractmethod
    def get_by_cliente_id(self, db: Session, cliente_id: int) -> list[Transaccion]: ...

    @abstractmethod
    def get_paginated_by_cliente(
        self,
        db: Session,
        cliente_id: int,
        page: int,
        limit: int,
        estado: EstadoTransaccionEnum | None,
        fecha_desde: date | None,
        fecha_hasta: date | None,
        proveedor_id: int | None = None,
    ) -> PaginatedTransaccionResponse: ...

    @abstractmethod
    def get_paginated_by_cliente_for_user(
        self,
        db: Session,
        cliente_id: int,
        current_user: Usuario,
        page: int,
        limit: int,
        estado: EstadoTransaccionEnum | None,
        fecha_desde: date | None,
        fecha_hasta: date | None,
    ) -> PaginatedTransaccionResponse: ...

    @abstractmethod
    def get_paginated_by_proveedor(
        self,
        db: Session,
        proveedor_id: int,
        page: int,
        limit: int,
        estado: EstadoTransaccionEnum | None,
        fecha_desde: date | None,
        fecha_hasta: date | None,
    ) -> PaginatedTransaccionResponse: ...

    @abstractmethod
    def escalar_validaciones_vencidas(self, db: Session) -> int: ...

    @abstractmethod
    def conceder_intento_extra(self, db: Session, transaccion_id: int): ...

    @abstractmethod
    def liberar_pedido_por_soporte(
        self, db: Session, transaccion_id: int, resolucion: str
    ): ...

    @abstractmethod
    def cerrar_caso_soporte(self, db: Session, transaccion_id: int): ...
