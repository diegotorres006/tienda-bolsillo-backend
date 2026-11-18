from datetime import datetime
from uuid import UUID

from sqlalchemy import Boolean, DateTime, ForeignKey, String, Uuid
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base


class PagoDeuna(Base):
    __tablename__ = "pagos_deuna"

    referencia: Mapped[str] = mapped_column(String(100), primary_key=True)
    historial_id: Mapped[int] = mapped_column(ForeignKey("historial_pagos.id"), unique=True)
    suscripcion_id: Mapped[int] = mapped_column(ForeignKey("suscripciones.id"))
    provider_reference: Mapped[str | None] = mapped_column(String(128), unique=True)
    provider_status: Mapped[str | None] = mapped_column(String(64))
    expires_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    notified_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    next_check_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    estado: Mapped[str] = mapped_column(String(16))

    historial = relationship("HistorialPago")
    suscripcion = relationship("SuscripcionNegocio")


class SolicitudPagoDeuna(Base):
    __tablename__ = "solicitudes_pago_deuna"

    checkout_key: Mapped[UUID] = mapped_column(Uuid, primary_key=True)
    referencia: Mapped[str] = mapped_column(ForeignKey("pagos_deuna.referencia"))


class EventoPagoDeuna(Base):
    __tablename__ = "eventos_pago_deuna"

    id: Mapped[int] = mapped_column(primary_key=True)
    referencia: Mapped[str | None] = mapped_column(ForeignKey("pagos_deuna.referencia"))
    event_key: Mapped[str] = mapped_column(String(128), unique=True)
    origen: Mapped[str] = mapped_column(String(16))
    estado: Mapped[str | None] = mapped_column(String(16))
    provider_status: Mapped[str | None] = mapped_column(String(64))
    payload_sha256: Mapped[str] = mapped_column(String(64))
    firma_verificada: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
