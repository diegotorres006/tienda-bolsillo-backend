from abc import ABC, abstractmethod
from decimal import Decimal

from sqlalchemy.orm import Session


class IGeoReverseService(ABC):
    """Resuelve una coordenada a la división territorial del catálogo INEC."""

    @abstractmethod
    def resolver_territorio(
        self, db: Session, lat: Decimal | float, lon: Decimal | float
    ) -> tuple[int | None, int | None, int | None]: ...

    @abstractmethod
    def completar_direccion_cliente(self, direccion_id: int) -> None: ...

    @abstractmethod
    def completar_solicitud(self, solicitud_id: int) -> None: ...
