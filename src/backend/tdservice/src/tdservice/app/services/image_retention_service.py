"""Retención de las fotos de pedidos y ofertas.

Una foto de pedido se guardaba para siempre: expirar un pedido nunca liberaba
nada y dar de baja la cuenta tampoco. Con varias fotos por pedido eso deja de
ser una molestia y pasa a ser el factor que decide cuánto crece la base.

Se purgan solo los pedidos CANCELADA y EXPIRADA, que son los que nunca
llegaron a una transacción -- cancelar exige que el pedido siga ACTIVO, o sea
antes de aceptar ninguna oferta. Los CERRADO y ACEPTADA conservan sus fotos
porque son la prueba visual de algo que se pagó y se entregó.

También caen las fotos de las ofertas de esos pedidos: son igual de
inalcanzables, y dejarlas afuera desaprovecharía la mayor parte del ahorro
cuando un pedido muerto arrastra varias ofertas con hasta cinco fotos cada
una.
"""

import logging
from datetime import datetime, timedelta

from sqlalchemy import func
from sqlalchemy.orm import Session

from tdservice.app.models.enums import EstadoSolicitudEnum
from tdservice.app.models.ImagenOferta import ImagenOferta
from tdservice.app.models.ImagenSolicitud import ImagenSolicitud
from tdservice.app.models.Oferta import Oferta
from tdservice.app.models.Solicitud import Solicitud
from tdservice.app.services.interfaces.image_retention_service import (
    IImageRetentionService,
)

logger = logging.getLogger(__name__)

ESTADOS_PURGABLES = (
    EstadoSolicitudEnum.CANCELADA,
    EstadoSolicitudEnum.EXPIRADA,
)


class ImageRetentionService(IImageRetentionService):
    def purgar_imagenes_de_pedidos_muertos(
        self, db: Session, dias: int
    ) -> tuple[int, int]:
        corte = datetime.now() - timedelta(days=dias)

        # fecha_cierre es cuándo el pedido dejó de estar vivo; los pedidos
        # anteriores a que esa columna se llenara caen a updated_at.
        ids = [
            fila[0]
            for fila in db.query(Solicitud.id)
            .filter(
                Solicitud.estado.in_(ESTADOS_PURGABLES),
                func.coalesce(Solicitud.fecha_cierre, Solicitud.updated_at)
                < corte,
            )
            .all()
        ]
        if not ids:
            return (0, 0)

        return self._borrar_de(db, ids)

    def purgar_imagenes_de_cliente(self, db: Session, cliente_id: int) -> int:
        ids = [
            fila[0]
            for fila in db.query(Solicitud.id)
            .filter(Solicitud.cliente_id == cliente_id)
            .all()
        ]
        if not ids:
            return 0

        borradas, _ = self._borrar_de(db, ids)
        return borradas

    @staticmethod
    def _borrar_de(db: Session, solicitud_ids: list[int]) -> tuple[int, int]:
        """Suelta las portadas y borra las fotos de esos pedidos y sus ofertas.

        Las portadas van primero porque `solicitudes.imagen_id` y
        `ofertas.imagen_id` apuntan a las filas que se están por borrar.
        """
        db.query(Solicitud).filter(Solicitud.id.in_(solicitud_ids)).update(
            {Solicitud.imagen_id: None}, synchronize_session=False
        )
        oferta_ids = [
            fila[0]
            for fila in db.query(Oferta.id)
            .filter(Oferta.solicitud_id.in_(solicitud_ids))
            .all()
        ]
        if oferta_ids:
            db.query(Oferta).filter(Oferta.id.in_(oferta_ids)).update(
                {Oferta.imagen_id: None}, synchronize_session=False
            )
        db.flush()

        fotos_pedido = (
            db.query(ImagenSolicitud)
            .filter(ImagenSolicitud.solicitud_id.in_(solicitud_ids))
            .delete(synchronize_session=False)
        )
        fotos_oferta = 0
        if oferta_ids:
            fotos_oferta = (
                db.query(ImagenOferta)
                .filter(ImagenOferta.oferta_id.in_(oferta_ids))
                .delete(synchronize_session=False)
            )

        db.commit()
        return (fotos_pedido, fotos_oferta)


def get_image_retention_service() -> IImageRetentionService:
    return ImageRetentionService()
