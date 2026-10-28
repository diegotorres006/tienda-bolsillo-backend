from abc import ABC, abstractmethod
from typing import Any

from sqlalchemy.orm import Session

from tdservice.app.schemas.request.parametro_sistema import (
    ParametroSistemaUpsertRequest,
)
from tdservice.app.schemas.response.parametro_sistema import ParametroSistemaSchema


class IParametroSistemaService(ABC):
    @abstractmethod
    def listar(self, db: Session) -> list[ParametroSistemaSchema]: ...

    @abstractmethod
    def obtener(self, db: Session, clave: str) -> ParametroSistemaSchema: ...

    @abstractmethod
    def obtener_valor(self, db: Session, clave: str, default: Any = None) -> Any: ...

    @abstractmethod
    def actualizar(
        self,
        db: Session,
        clave: str,
        data: ParametroSistemaUpsertRequest,
        usuario_id: int,
    ) -> ParametroSistemaSchema: ...

    @abstractmethod
    def crear(
        self,
        db: Session,
        clave: str,
        data: ParametroSistemaUpsertRequest,
        usuario_id: int,
    ) -> ParametroSistemaSchema: ...
