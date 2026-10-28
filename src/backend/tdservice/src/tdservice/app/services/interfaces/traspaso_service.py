from abc import ABC, abstractmethod

from sqlalchemy.orm import Session

from tdservice.app.models.Usuario import Usuario
from tdservice.app.schemas.response.traspaso import (
    CadenaEscalamientoSchema,
    TraspasoSchema,
)


class ITraspasoService(ABC):
    """Traspaso de Solicitudes entre locales de la misma red (Fase 4 /
    HU-2c). Las notificaciones asociadas corren sincrónicamente (ver
    `NotificationService._notificar_entrega`/`dispute_opened_to_provider_notify`
    para el mismo patrón ya usado): tanto los endpoints como el job de
    escalamiento periódico llaman a estos métodos, y el job no tiene
    `BackgroundTasks` disponible."""

    @abstractmethod
    def crear_traspaso(
        self,
        db: Session,
        solicitud_id: int,
        current_user: Usuario,
        destino_local_id: int,
        oferta_id: int | None = None,
    ) -> TraspasoSchema: ...

    @abstractmethod
    def ack_traspaso(
        self, db: Session, traspaso_id: int, current_user: Usuario
    ) -> TraspasoSchema: ...

    @abstractmethod
    def declinar_traspaso(
        self, db: Session, traspaso_id: int, current_user: Usuario
    ) -> TraspasoSchema: ...

    @abstractmethod
    def listar_pendientes(
        self, db: Session, current_user: Usuario
    ) -> list[TraspasoSchema]: ...

    @abstractmethod
    def escalar_o_cancelar_vencidos(self, db: Session) -> int: ...

    @abstractmethod
    def get_cadena(
        self, db: Session, proveedor_id: int
    ) -> list[CadenaEscalamientoSchema]: ...

    @abstractmethod
    def set_cadena(
        self, db: Session, proveedor_id: int, local_ids: list[int]
    ) -> list[CadenaEscalamientoSchema]: ...
