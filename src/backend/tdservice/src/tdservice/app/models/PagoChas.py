from datetime import datetime
from uuid import UUID

from sqlalchemy import DateTime, ForeignKey, String, Text, func
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base
from tdservice.app.models.Suscripcion import HistorialPago


class PagoChas(Base):
    __tablename__ = "pagos_chas"

    referencia: Mapped[UUID] = mapped_column(primary_key=True)
    notified_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    historial_id: Mapped[int] = mapped_column(ForeignKey("historial_pagos.id"), unique=True)
    suscripcion_id: Mapped[int] = mapped_column(ForeignKey("suscripciones.id"))
    order_id: Mapped[str | None] = mapped_column(String(128), unique=True)
    qr_base64: Mapped[str | None] = mapped_column(Text)
    expires_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    next_check_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
    estado: Mapped[str] = mapped_column(String(16))
    historial: Mapped[HistorialPago] = relationship()


class SolicitudPagoChas(Base):
    __tablename__ = "solicitudes_pago_chas"

    checkout_key: Mapped[UUID] = mapped_column(primary_key=True)
    referencia: Mapped[UUID] = mapped_column(ForeignKey("pagos_chas.referencia"))
