from datetime import datetime
from uuid import UUID

from sqlalchemy import DateTime, ForeignKey, String, func
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base
from tdservice.app.models.Suscripcion import HistorialPago


class PagoTarjeta(Base):
    __tablename__ = "pagos_tarjeta"

    referencia: Mapped[UUID] = mapped_column(primary_key=True)
    historial_id: Mapped[int] = mapped_column(ForeignKey("historial_pagos.id"), unique=True)
    suscripcion_id: Mapped[int] = mapped_column(ForeignKey("suscripciones.id"))
    marca_tarjeta: Mapped[str] = mapped_column(String(30))
    ultimos_cuatro: Mapped[str] = mapped_column(String(4))
    titular: Mapped[str] = mapped_column(String(150))
    gateway_reference: Mapped[str | None] = mapped_column(String(128), unique=True)
    codigo_autorizacion: Mapped[str | None] = mapped_column(String(64))
    estado: Mapped[str] = mapped_column(String(20))
    notified_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now(), onupdate=func.now())

    historial: Mapped[HistorialPago] = relationship()


class SolicitudPagoTarjeta(Base):
    __tablename__ = "solicitudes_pago_tarjeta"

    checkout_key: Mapped[UUID] = mapped_column(primary_key=True)
    referencia: Mapped[UUID] = mapped_column(ForeignKey("pagos_tarjeta.referencia"))
