from datetime import datetime
from typing import TYPE_CHECKING

from sqlalchemy import DateTime, ForeignKey, Integer, text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base

if TYPE_CHECKING:
    from tdservice.app.models.Proveedor import LocalProveedor


class CadenaEscalamiento(Base):
    """Orden en el que un traspaso sin confirmar avanza de local en local
    dentro de la misma red (Fase 4 / HU-2c). Editable por el dueño; si el
    proveedor no configuró ninguna fila, el servicio deriva un orden por
    defecto (alta de las sucursales, matriz al final) sin necesitar filas
    aquí -- esta tabla solo existe para el caso en que el dueño quiere un
    orden distinto al de alta."""

    __tablename__ = "cadena_escalamiento"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    proveedor_id: Mapped[int] = mapped_column(
        ForeignKey("proveedores.id", ondelete="CASCADE"), nullable=False
    )
    local_id: Mapped[int] = mapped_column(
        ForeignKey("locales_proveedor.id", ondelete="CASCADE"), nullable=False
    )
    orden: Mapped[int] = mapped_column(Integer, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime, server_default=text("now()")
    )

    local: Mapped["LocalProveedor"] = relationship(foreign_keys=[local_id])
