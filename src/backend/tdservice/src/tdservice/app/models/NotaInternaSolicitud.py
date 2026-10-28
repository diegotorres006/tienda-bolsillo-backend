from datetime import datetime
from typing import TYPE_CHECKING

from sqlalchemy import DateTime, ForeignKey, Integer, Text, text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base

if TYPE_CHECKING:
    from tdservice.app.models.Proveedor import LocalProveedor
    from tdservice.app.models.Solicitud import Solicitud
    from tdservice.app.models.Usuario import Usuario


class NotaInternaSolicitud(Base):
    """Nota interna de una red de proveedor sobre una Solicitud (Fase 3 /
    HU-2b): coordinación entre el dueño y sus sucursales, invisible para el
    cliente. `proveedor_id` se guarda en la nota (no se deriva del autor en
    cada lectura) porque la misma Solicitud puede tener hilos independientes
    de varias redes de proveedor distintas que la tienen en su radio -- el
    filtro de visibilidad es (solicitud_id, proveedor_id), nunca solo
    solicitud_id."""

    __tablename__ = "notas_internas_solicitud"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    solicitud_id: Mapped[int] = mapped_column(
        ForeignKey("solicitudes.id", ondelete="CASCADE"), nullable=False
    )
    proveedor_id: Mapped[int] = mapped_column(
        ForeignKey("proveedores.id", ondelete="CASCADE"), nullable=False
    )
    usuario_id: Mapped[int] = mapped_column(ForeignKey("usuarios.id"), nullable=False)
    local_id: Mapped[int | None] = mapped_column(
        ForeignKey("locales_proveedor.id"), nullable=True
    )
    mensaje: Mapped[str] = mapped_column(Text, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime, server_default=text("now()")
    )

    solicitud: Mapped["Solicitud"] = relationship(foreign_keys=[solicitud_id])
    usuario: Mapped["Usuario"] = relationship(foreign_keys=[usuario_id])
    local: Mapped["LocalProveedor | None"] = relationship(foreign_keys=[local_id])
