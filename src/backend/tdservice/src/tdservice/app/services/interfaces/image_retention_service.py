from abc import ABC, abstractmethod

from sqlalchemy.orm import Session


class IImageRetentionService(ABC):
    @abstractmethod
    def purgar_imagenes_de_pedidos_muertos(
        self, db: Session, dias: int
    ) -> tuple[int, int]:
        """Libera las fotos de los pedidos que ya no llevan a ninguna parte.

        Returns:
            (fotos de pedido borradas, fotos de oferta borradas)
        """

    @abstractmethod
    def purgar_imagenes_de_cliente(self, db: Session, cliente_id: int) -> int:
        """Borra todas las fotos de los pedidos de un cliente."""
