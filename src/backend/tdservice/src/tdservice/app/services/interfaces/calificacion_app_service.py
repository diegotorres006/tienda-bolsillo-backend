from abc import ABC, abstractmethod

from sqlalchemy.orm import Session

from tdservice.app.models.enums import AspectoCalificacionEnum
from tdservice.app.schemas.request.calificacion_app import (
    CalificacionAppCreateRequest,
    CalificacionAppUpdateRequest,
)
from tdservice.app.schemas.response.calificacion_app import (
    CalificacionAppListSchema,
    CalificacionAppSchema,
    PaginatedCalificacionesResponse,
)


class ICalificacionAppService(ABC):
    @abstractmethod
    def create_calificacion(
        self, db: Session, calificacion_data: CalificacionAppCreateRequest, usuario_id: int
    ) -> CalificacionAppSchema: ...

    @abstractmethod
    def get_calificacion_by_id(self, db: Session, calificacion_id: int) -> CalificacionAppSchema: ...

    @abstractmethod
    def update_calificacion(
        self,
        db: Session,
        calificacion_id: int,
        calificacion_data: CalificacionAppUpdateRequest,
        usuario_id: int,
    ) -> CalificacionAppSchema: ...

    @abstractmethod
    def delete_calificacion(self, db: Session, calificacion_id: int, usuario_id: int) -> None: ...

    @abstractmethod
    def get_calificaciones_paginated(
        self,
        db: Session,
        page: int = 1,
        limit: int = 10,
        usuario_id: int | None = None,
        aspecto_evaluado: AspectoCalificacionEnum | None = None,
        puntuacion_min: int | None = None,
        puntuacion_max: int | None = None,
    ) -> PaginatedCalificacionesResponse: ...

    @abstractmethod
    def get_my_calificaciones(
        self, db: Session, usuario_id: int
    ) -> list[CalificacionAppListSchema]: ...
