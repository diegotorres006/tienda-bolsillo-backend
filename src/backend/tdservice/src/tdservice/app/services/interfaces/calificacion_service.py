from abc import ABC, abstractmethod

from fastapi import BackgroundTasks
from sqlalchemy.orm import Session

from tdservice.app.models.Usuario import Usuario
from tdservice.app.schemas.request.calificacion import (
    CalificacionTransaccionCreateRequest,
)
from tdservice.app.schemas.response.calificacion import (
    CalificacionPromedioSchema,
    CalificacionTransaccionResponse,
)


class ICalificacionService(ABC):
    @abstractmethod
    def get_mi_promedio(self, db: Session, usuario_id: int) -> CalificacionPromedioSchema: ...

    @abstractmethod
    def ya_califico_transaccion(
        self, db: Session, transaccion_id: int, usuario_id: int
    ) -> bool: ...

    @abstractmethod
    def create_transaccion_calificacion(
        self,
        db: Session,
        data: CalificacionTransaccionCreateRequest,
        current_user: Usuario,
        background_tasks: BackgroundTasks | None = None,
    ) -> CalificacionTransaccionResponse: ...

    @abstractmethod
    def revelar_por_transaccion(self, db: Session, transaccion_id: int) -> int: ...

    @abstractmethod
    def revelar_vencidas(self, db: Session) -> int: ...
