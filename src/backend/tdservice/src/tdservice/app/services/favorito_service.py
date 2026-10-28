from fastapi import status
from sqlalchemy.orm import Session

from tdservice.app.core.exceptions import BussinesException
from tdservice.app.models.Favorito import ProveedorFavorito
from tdservice.app.models.Usuario import Usuario
from tdservice.app.repository.cliente_repository import get_cliente_by_id
from tdservice.app.repository.favorito_repository import (
    create_favorito,
    get_favorito,
)
from tdservice.app.repository.proveedor_repository import get_proveedor_by_id
from tdservice.app.repository.transaccion_repository import (
    get_by_id as get_transaccion_by_id,
)
from tdservice.app.schemas.request.favorito import FavoritoTransaccionCreateRequest
from tdservice.app.schemas.response.favorito import FavoritoSchema
from tdservice.app.services.interfaces.favorito_service import IFavoritoService


class FavoritoService(IFavoritoService):
    def add_favorito_from_transaccion(
        self,
        db: Session,
        data: FavoritoTransaccionCreateRequest,
        current_user: Usuario,
    ) -> FavoritoSchema:
        transaccion = get_transaccion_by_id(db, data.transaccion_id)
        if not transaccion:
            raise BussinesException(
                detail="Transacción no encontrada",
                status_code=status.HTTP_404_NOT_FOUND,
            )

        cliente = get_cliente_by_id(db, transaccion.cliente_id)
        proveedor = get_proveedor_by_id(db, transaccion.proveedor_id)
        if not cliente or not proveedor:
            raise BussinesException(
                detail="La transacción no tiene perfiles válidos de cliente/proveedor",
                status_code=status.HTTP_409_CONFLICT,
            )

        if cliente.usuario_id != current_user.id:
            raise BussinesException(
                detail="No autorizado para marcar favorito en esta transacción",
                status_code=status.HTTP_403_FORBIDDEN,
            )

        existente = get_favorito(db, cliente.id, proveedor.id)
        if existente:
            return FavoritoSchema.model_validate(existente)

        favorito = ProveedorFavorito(cliente_id=cliente.id, proveedor_id=proveedor.id)
        favorito = create_favorito(db, favorito)
        return FavoritoSchema.model_validate(favorito)


def get_favorito_service() -> IFavoritoService:
    return FavoritoService()
