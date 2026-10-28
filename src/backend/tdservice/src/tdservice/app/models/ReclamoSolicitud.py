from datetime import datetime
from typing import TYPE_CHECKING

from sqlalchemy import DateTime, ForeignKey, Integer, UniqueConstraint, text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base

if TYPE_CHECKING:
    from tdservice.app.models.Proveedor import LocalProveedor
    from tdservice.app.models.Solicitud import Solicitud


class ReclamoSolicitud(Base):
    """Reclamo de "estoy armando una oferta" sobre una Solicitud (Brecha 5,
    HU-2a), uno por proveedor -- no una casilla global compartida por todo
    el marketplace. Con `UNIQUE(solicitud_id, proveedor_id)`, cada negocio
    tiene su propio cupo: dos negocios sin relación entre sí pueden
    reclamar y ofertar en paralelo sin pisarse; dos sucursales del MISMO
    negocio (mismo proveedor_id) siguen bloqueándose entre sí como antes.

    No reemplaza a `Solicitud.reclamada_por_local_id`/`reclamada_expira_en`
    -- esas columnas siguen siendo de `traspaso_service.py` (cadena de
    escalamiento, Fase 4), un concepto relacionado pero distinto ("a qué
    local le toca el turno") que RequestService.reclamar_solicitud solo
    lee, nunca escribe."""

    __tablename__ = "reclamos_solicitud"
    __table_args__ = (
        UniqueConstraint(
            "solicitud_id", "proveedor_id", name="uq_reclamos_solicitud_proveedor"
        ),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    solicitud_id: Mapped[int] = mapped_column(
        ForeignKey("solicitudes.id", ondelete="CASCADE"), nullable=False
    )
    proveedor_id: Mapped[int] = mapped_column(
        ForeignKey("proveedores.id", ondelete="CASCADE"), nullable=False
    )
    local_id: Mapped[int] = mapped_column(
        ForeignKey("locales_proveedor.id"), nullable=False
    )
    expira_en: Mapped[datetime] = mapped_column(DateTime, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime, server_default=text("now()")
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime, server_default=text("now()"), onupdate=datetime.now
    )

    solicitud: Mapped["Solicitud"] = relationship(foreign_keys=[solicitud_id])
    local: Mapped["LocalProveedor"] = relationship(foreign_keys=[local_id])
