from abc import ABC, abstractmethod
from datetime import date
from decimal import Decimal

from fastapi import BackgroundTasks
from sqlalchemy.orm import Session

from tdservice.app.models.Cliente import Cliente
from tdservice.app.models.enums import EstadoSolicitudEnum, TipoSolicitudEnum
from tdservice.app.schemas.request.oferta import OfertaAcceptRequest
from tdservice.app.schemas.request.solicitud import SolicitudCreateRequest
from tdservice.app.schemas.response.oferta import OfertaOrdenadaSchema
from tdservice.app.schemas.response.solicitud import (
    PaginatedOfertasPendientesPagoResponse,
    PaginatedRequestsResponse,
    SolicitudCreateResponse,
    SolicitudDescartadaSchema,
    SolicitudReclamoSchema,
)


class IRequestService(ABC):
    @abstractmethod
    def get_my_requests(
        self,
        db: Session,
        cliente_id: int,
        page: int = 1,
        limit: int = 10,
        estados: list[str] | None = None,
    ) -> PaginatedRequestsResponse: ...

    @abstractmethod
    def get_requests_for_provider(
        self,
        db: Session,
        proveedor_id: int,
        page: int = 1,
        limit: int = 10,
        exclude_mine: bool = False,
        estado: EstadoSolicitudEnum | None = None,
        tipo_solicitud: TipoSolicitudEnum | None = None,
        fecha_desde: date | None = None,
        fecha_hasta: date | None = None,
        solo_vigentes: bool = True,
        orden: str = "recientes",
    ) -> PaginatedRequestsResponse: ...

    @abstractmethod
    def get_request_by_id(
        self, db: Session, cliente_id: int, solicitud_id: int
    ) -> SolicitudCreateResponse: ...

    @abstractmethod
    def get_request_by_id_for_provider(
        self, db: Session, solicitud_id: int
    ) -> SolicitudCreateResponse: ...

    @abstractmethod
    def create_request(
        self,
        db: Session,
        cliente: Cliente,
        request_data: SolicitudCreateRequest,
        background_tasks: BackgroundTasks | None = None,
    ) -> SolicitudCreateResponse: ...

    @abstractmethod
    def update_request(
        self,
        db: Session,
        cliente_id: int,
        solicitud_id: int,
        *,
        descripcion: str | None = None,
        fotos_base64: list[str] | None = None,
        latitud: Decimal | None = None,
        longitud: Decimal | None = None,
        radio_busqueda_km: Decimal | None = None,
        fecha_expiracion_str: str | None = None,
        tipo_solicitud: TipoSolicitudEnum | None = None,
        categoria_ids: list[int] | None = None,
        categoria_otro: str | None = None,
        cliente_direccion_id: int | None = None,
        apply_cliente_direccion: bool = False,
        referencia_entrega: str | None = None,
        calle_principal: str | None = None,
        calle_secundaria: str | None = None,
        numero_casa: str | None = None,
        background_tasks: BackgroundTasks | None = None,
    ) -> SolicitudCreateResponse: ...

    @abstractmethod
    def delete_request(self, db: Session, cliente_id: int, solicitud_id: int) -> None: ...

    @abstractmethod
    def get_offer_detail(
        self, db: Session, cliente_id: int, solicitud_id: int, oferta_id: int
    ) -> OfertaOrdenadaSchema: ...

    @abstractmethod
    def accept_offer(
        self,
        db: Session,
        cliente_id: int,
        solicitud_id: int,
        oferta_id: int,
        accept_data: OfertaAcceptRequest,
        background_tasks: BackgroundTasks | None = None,
    ) -> OfertaOrdenadaSchema: ...

    @abstractmethod
    def reject_offer(
        self,
        db: Session,
        cliente_id: int,
        solicitud_id: int,
        oferta_id: int,
    ) -> OfertaOrdenadaSchema: ...

    @abstractmethod
    def close_request(
        self, db: Session, cliente_id: int, solicitud_id: int
    ) -> SolicitudCreateResponse: ...

    @abstractmethod
    def close_expired_requests(self, db: Session) -> int: ...

    @abstractmethod
    def get_ofertas_pendientes_pago(
        self, db: Session, cliente_id: int, page: int, limit: int
    ) -> PaginatedOfertasPendientesPagoResponse: ...

    @abstractmethod
    def descartar_solicitud(
        self, db: Session, proveedor_id: int, solicitud_id: int
    ) -> SolicitudDescartadaSchema: ...

    @abstractmethod
    def reclamar_solicitud(
        self, db: Session, solicitud_id: int, local_id: int, proveedor_id: int
    ) -> SolicitudReclamoSchema: ...

    @abstractmethod
    def confirmar_pedido(self, db: Session, oferta_id: int, proveedor_id: int): ...

    @abstractmethod
    def rechazar_pedido(self, db: Session, oferta_id: int, proveedor_id: int): ...

    @abstractmethod
    def expirar_confirmaciones_vencidas(self, db: Session) -> int: ...

    @abstractmethod
    def expirar_reservas_vencidas(self, db: Session) -> int: ...

    @abstractmethod
    def avisar_reservas_por_vencer(self, db: Session) -> int: ...

    @abstractmethod
    def ampliar_radio_sin_ofertas(self, db: Session) -> int: ...

    @abstractmethod
    def republicar_solicitud(
        self,
        db: Session,
        cliente_id: int,
        solicitud_id: int,
        background_tasks=None,
    ) -> SolicitudCreateResponse: ...
