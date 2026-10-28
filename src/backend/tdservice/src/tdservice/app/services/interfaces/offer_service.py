from abc import ABC, abstractmethod
from datetime import date

from fastapi import BackgroundTasks
from sqlalchemy.orm import Session

from tdservice.app.models.enums import EstadoOfertaEnum
from tdservice.app.models.Oferta import Oferta
from tdservice.app.schemas.request.oferta import (
    OfertaCreateRequest,
    OfertaUpdateRequest,
)
from tdservice.app.schemas.response.oferta import (
    DistanciaEstimadaSchema,
    ModalidadEntregaEnum,
    OfertaOrdenadaSchema,
    OfertaSchema,
    OfertasOrdenadasPaginadasResponse,
    OfertasOrdenadasResponse,
    OfferReadinessSchema,
    OrdenOfertasEnum,
    PaginatedOffersResponse,
)


class IOfferService(ABC):
    @abstractmethod
    def create_offer(
        self,
        db: Session,
        offer_data: OfertaCreateRequest,
        background_tasks: BackgroundTasks | None = None,
    ) -> OfertaSchema: ...

    @abstractmethod
    def update_offer(
        self,
        db: Session,
        offer_id: int,
        offer_data: OfertaUpdateRequest,
        proveedor_id: int,
        background_tasks: BackgroundTasks | None = None,
    ) -> OfertaSchema: ...

    @abstractmethod
    def cancelar_oferta(
        self,
        db: Session,
        offer_id: int,
        proveedor_id: int,
        background_tasks: BackgroundTasks | None = None,
    ) -> OfertaSchema: ...

    @abstractmethod
    def get_offer_readiness(self, db: Session, proveedor) -> OfferReadinessSchema: ...

    @abstractmethod
    def estimar_distancia_para_oferta(
        self, db: Session, solicitud_id: int, local_id: int, proveedor
    ) -> DistanciaEstimadaSchema: ...

    @abstractmethod
    def get_my_offers(
        self,
        db: Session,
        proveedor_id: int,
        page: int = 1,
        limit: int = 10,
        estados: list[EstadoOfertaEnum] | None = None,
        solicitud_id: int | None = None,
        fecha_desde: date | None = None,
        fecha_hasta: date | None = None,
        local_id: int | None = None,
    ) -> PaginatedOffersResponse: ...

    @abstractmethod
    def get_offers_for_request_ordered(
        self, db: Session, solicitud_id: int, cliente_id: int
    ) -> OfertasOrdenadasResponse: ...

    @abstractmethod
    def get_offers_for_request_filtered(
        self,
        db: Session,
        solicitud_id: int,
        cliente_id: int,
        orden: OrdenOfertasEnum = OrdenOfertasEnum.MEJOR_PRECIO,
        modalidad: ModalidadEntregaEnum = ModalidadEntregaEnum.TODAS,
        page: int = 1,
        limit: int = 10,
    ) -> OfertasOrdenadasPaginadasResponse: ...

    @abstractmethod
    def recalculate_distances_for_local(self, db: Session, local_id: int) -> None: ...

    @abstractmethod
    def recalculate_distances_for_local_task(self, local_id: int) -> None: ...

    @abstractmethod
    def build_oferta_ordenada_schema(
        self,
        oferta: Oferta,
        distancia: float | None = None,
        score: float | None = None,
        ratings: dict[int, tuple[float, int]] | None = None,
    ) -> OfertaOrdenadaSchema: ...
