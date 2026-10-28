from abc import ABC, abstractmethod
from datetime import date

from sqlalchemy.orm import Session

from tdservice.app.schemas.response.metrics import (
    MetricasNegocioResponse,
    MetricasPorCategoriaResponse,
    MetricasPorDiaSemanaResponse,
    MetricasSerieResponse,
    PaginatedMetricasNegocioResponse,
)


class IMetricsService(ABC):
    @abstractmethod
    def get_metrics_for_business(
        self,
        db: Session,
        proveedor_id: int,
        fecha_desde: date | None = None,
        fecha_hasta: date | None = None,
    ) -> MetricasNegocioResponse: ...

    @abstractmethod
    def get_metrics_ranking(
        self,
        db: Session,
        page: int,
        limit: int,
        fecha_desde: date | None = None,
        fecha_hasta: date | None = None,
    ) -> PaginatedMetricasNegocioResponse: ...

    @abstractmethod
    def get_metrics_series_for_business(
        self,
        db: Session,
        proveedor_id: int,
        fecha_desde: date,
        fecha_hasta: date,
    ) -> MetricasSerieResponse: ...

    @abstractmethod
    def get_metrics_por_categoria_for_business(
        self,
        db: Session,
        proveedor_id: int,
        fecha_desde: date | None,
        fecha_hasta: date | None,
    ) -> MetricasPorCategoriaResponse: ...

    @abstractmethod
    def get_metrics_por_dia_semana_for_business(
        self,
        db: Session,
        proveedor_id: int,
        fecha_desde: date,
        fecha_hasta: date,
    ) -> MetricasPorDiaSemanaResponse: ...
