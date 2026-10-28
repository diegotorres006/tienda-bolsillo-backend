from abc import ABC, abstractmethod

from fastapi import BackgroundTasks
from sqlalchemy.orm import Session

from tdservice.app.models.Entrega import Entrega
from tdservice.app.models.enums import EstadoEntregaEnum, EstadoTransaccionEnum
from tdservice.app.models.Transaccion import Transaccion
from tdservice.app.models.Usuario import Usuario
from tdservice.app.schemas.response.entrega_list import PaginatedEntregaListResponse


class IEntregaService(ABC):
    @abstractmethod
    def get_mis_entregas(
        self,
        db: Session,
        current_user: Usuario,
        actor: str,
        page: int,
        limit: int,
        estado_entrega: EstadoEntregaEnum | None = None,
        estado_transaccion: EstadoTransaccionEnum | None = None,
        solo_activas: bool = False,
    ) -> PaginatedEntregaListResponse: ...

    @abstractmethod
    def create_for_transaccion(
        self, db: Session, transaccion: Transaccion, commit: bool = False
    ) -> Entrega | None: ...

    @abstractmethod
    def update_estado_by_transaccion(
        self,
        db: Session,
        transaccion_id: int,
        proveedor_id: int,
        nuevo_estado: EstadoEntregaEnum,
        codigo_seguimiento: str | None = None,
        observaciones: str | None = None,
        background_tasks: BackgroundTasks | None = None,
    ) -> Transaccion: ...

    @abstractmethod
    def confirmar_by_transaccion(
        self,
        db: Session,
        transaccion_id: int,
        cliente_id: int,
        codigo_confirmacion: str | None = None,
        background_tasks: BackgroundTasks | None = None,
    ) -> Transaccion: ...

    @abstractmethod
    def registrar_entrega_por_proveedor(
        self,
        db: Session,
        transaccion_id: int,
        proveedor_id: int,
        codigo_confirmacion: str | None = None,
        observaciones: str | None = None,
        background_tasks: BackgroundTasks | None = None,
    ): ...

    @abstractmethod
    def abrir_disputa(
        self,
        db: Session,
        transaccion_id: int,
        cliente_id: int,
        motivo: str,
        background_tasks: BackgroundTasks | None = None,
    ): ...

    @abstractmethod
    def cerrar_entregas_vencidas(self, db: Session) -> int: ...

    @abstractmethod
    def retirar_disputa(
        self, db: Session, transaccion_id: int, cliente_id: int
    ): ...

    @abstractmethod
    def resolver_disputa(
        self,
        db: Session,
        transaccion_id: int,
        usuario_id: int,
        a_favor,
        resolucion: str,
    ): ...

    @abstractmethod
    def escalar_entregas_sin_confirmar(self, db: Session) -> int: ...
