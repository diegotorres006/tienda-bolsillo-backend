from abc import ABC, abstractmethod

from sqlalchemy.orm import Session

from tdservice.app.models.Usuario import Usuario
from tdservice.app.schemas.request.favorito import FavoritoTransaccionCreateRequest
from tdservice.app.schemas.response.favorito import FavoritoSchema


class IFavoritoService(ABC):
    @abstractmethod
    def add_favorito_from_transaccion(
        self,
        db: Session,
        data: FavoritoTransaccionCreateRequest,
        current_user: Usuario,
    ) -> FavoritoSchema: ...
