from datetime import datetime
from decimal import Decimal

from sqlalchemy import Boolean, DateTime, Enum, ForeignKey, Numeric, String
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base
from tdservice.app.models.enums import EstadoSuscripcionEnum, TipoPlanEnum


class Plan(Base):
    __tablename__ = "planes"

    id: Mapped[int] = mapped_column(primary_key=True)
    tipo: Mapped[TipoPlanEnum] = mapped_column(
        Enum(TipoPlanEnum, name="tipo_plan_enum", create_type=False),
        unique=True,
        nullable=False,
    )
    nombre: Mapped[str] = mapped_column(String(100), nullable=False)
    descripcion: Mapped[str | None] = mapped_column(String(255))
    # Precio total del periodo de duracion_dias (no necesariamente mensual:
    # anual/semestral cobran una sola vez por todo el periodo), sin IVA.
    precio: Mapped[Decimal] = mapped_column(Numeric(10, 2), nullable=False)
    duracion_dias: Mapped[int | None] = mapped_column(nullable=True)
    dias_prueba_gratis: Mapped[int] = mapped_column(default=0)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True)
    
    created_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.now, onupdate=datetime.now)

    suscripciones: Mapped[list["SuscripcionNegocio"]] = relationship(back_populates="plan")


class SuscripcionNegocio(Base):
    __tablename__ = "suscripciones"

    id: Mapped[int] = mapped_column(primary_key=True)
    proveedor_id: Mapped[int] = mapped_column(ForeignKey("proveedores.id"), nullable=False)
    plan_id: Mapped[int] = mapped_column(ForeignKey("planes.id"), nullable=False)

    estado: Mapped[EstadoSuscripcionEnum] = mapped_column(
        Enum(EstadoSuscripcionEnum, name="estado_suscripcion_enum", create_type=False),
        default=EstadoSuscripcionEnum.PERIODO_GRACIA,
    )

    fecha_inicio: Mapped[datetime] = mapped_column(DateTime, default=datetime.now)
    fecha_vencimiento: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)

    renovacion_automatica: Mapped[bool] = mapped_column(Boolean, default=False)

    created_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.now, onupdate=datetime.now)

    plan: Mapped["Plan"] = relationship(back_populates="suscripciones")
    proveedor: Mapped["Proveedor"] = relationship(back_populates="suscripcion")
    pagos: Mapped[list["HistorialPago"]] = relationship(back_populates="suscripcion")

    @property
    def estado_efectivo(self) -> EstadoSuscripcionEnum:
        """Estado real de la suscripción considerando fecha_vencimiento.

        No hay scheduler en el proyecto que actualice `estado` cuando vence
        el tiempo pagado/de gracia, así que ACTIVA/PERIODO_GRACIA con fecha
        pasada se reinterpretan como VENCIDA en el momento de la consulta,
        en vez de depender de un job para mantener la columna al día.
        """
        vencible = (EstadoSuscripcionEnum.ACTIVA, EstadoSuscripcionEnum.PERIODO_GRACIA)
        if (
            self.estado in vencible
            and self.fecha_vencimiento is not None
            and self.fecha_vencimiento < datetime.now()
        ):
            return EstadoSuscripcionEnum.VENCIDA
        return self.estado

    def esta_vencida(self) -> bool:
        return self.estado_efectivo == EstadoSuscripcionEnum.VENCIDA

    # Umbrales del aviso de renovacion (dias antes de fecha_vencimiento).
    # Se calcula al vuelo cuando el proveedor abre la app -- sin scheduler,
    # el aviso solo aparece si justo hoy cae en uno de estos 3 dias.
    _UMBRALES_AVISO = (10, 5, 2)

    @property
    def dias_restantes(self) -> int | None:
        if self.fecha_vencimiento is None:
            return None
        return (self.fecha_vencimiento - datetime.now()).days

    @property
    def aviso_umbral(self) -> int | None:
        dias = self.dias_restantes
        return dias if dias in self._UMBRALES_AVISO else None


class HistorialPago(Base):
    __tablename__ = "historial_pagos"

    id: Mapped[int] = mapped_column(primary_key=True)
    suscripcion_id: Mapped[int] = mapped_column(ForeignKey("suscripciones.id"), nullable=False)
    
    transaccion_id_deuna: Mapped[str | None] = mapped_column(String(100), unique=True)
    monto: Mapped[Decimal] = mapped_column(Numeric(10, 2), nullable=False)
    moneda: Mapped[str] = mapped_column(String(3), default="USD")
    
    estado_pago: Mapped[str] = mapped_column(String(50), default="PENDING")
    
    deeplink: Mapped[str | None] = mapped_column(String(255))
    
    created_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.now, onupdate=datetime.now)

    suscripcion: Mapped["SuscripcionNegocio"] = relationship(back_populates="pagos")
