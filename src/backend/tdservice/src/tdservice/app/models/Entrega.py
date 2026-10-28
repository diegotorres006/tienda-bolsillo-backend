from datetime import datetime
from decimal import Decimal

from sqlalchemy import DECIMAL, Boolean, DateTime, Enum, ForeignKey, String, Text, text
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base
from tdservice.app.models.enums import (
    EstadoEntregaEnum,
    MetodoEntregaEnum,
    ResolucionDisputaEnum,
)


class Entrega(Base):

    __tablename__ = "entregas"

    id: Mapped[int] = mapped_column(primary_key=True)
    transaccion_id: Mapped[int | None] = mapped_column(
        ForeignKey("transacciones.id"), unique=True, nullable=True
    )
    metodo_entrega: Mapped[MetodoEntregaEnum] = mapped_column(
        Enum(MetodoEntregaEnum, name="tipo_entrega_enum"),
        default=MetodoEntregaEnum.EN_LOCAL,
        nullable=False,
    )
    estado_entrega: Mapped[EstadoEntregaEnum] = mapped_column(
        Enum(EstadoEntregaEnum, name="estado_entrega_enum"),
        default=EstadoEntregaEnum.PENDIENTE_PREPARACION,
        nullable=False,
    )
    nombre_receptor: Mapped[str | None] = mapped_column(String(100), nullable=True)
    telefono_receptor: Mapped[str | None] = mapped_column(String(20), nullable=True)
    costo_entrega: Mapped[Decimal | None] = mapped_column(
        DECIMAL(10, 4), nullable=True
    )
    direccion_entrega: Mapped[dict | None] = mapped_column(JSONB, nullable=True)
    codigo_seguimiento: Mapped[str | None] = mapped_column(String(500), nullable=True)
    codigo_confirmacion: Mapped[str | None] = mapped_column(String(20), nullable=True)
    fecha_lista: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    fecha_despacho: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    fecha_entrega: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    observaciones: Mapped[str | None] = mapped_column(Text, nullable=True)
    # Distingue una entrega probada (el cliente mostró su código) de una
    # declarada por el proveedor. Solo la probada se cierra sola.
    confirmada_con_codigo: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default=text("false")
    )
    # Hasta cuándo el cliente puede reclamar antes del cierre automático.
    fecha_cierre_ventana: Mapped[datetime | None] = mapped_column(
        DateTime, nullable=True
    )
    motivo_disputa: Mapped[str | None] = mapped_column(Text, nullable=True)
    disputa_a_favor: Mapped[ResolucionDisputaEnum | None] = mapped_column(
        Enum(ResolucionDisputaEnum, name="resolucion_disputa_enum", create_type=False),
        nullable=True,
    )
    resolucion_disputa: Mapped[str | None] = mapped_column(Text, nullable=True)
    fecha_resolucion_disputa: Mapped[datetime | None] = mapped_column(
        DateTime, nullable=True
    )
    resuelta_por_usuario_id: Mapped[int | None] = mapped_column(
        ForeignKey("usuarios.id"), nullable=True
    )
    # El reembolso queda registrado como obligación; sin custodia del dinero
    # la plataforma no puede ejecutarlo por su cuenta.
    requiere_reembolso: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default=text("false")
    )
    recordatorio_enviado: Mapped[bool] = mapped_column(Boolean, default=False)
    fecha_recordatorio_enviado: Mapped[datetime | None] = mapped_column(
        DateTime, nullable=True
    )
    recordatorio_proveedor_enviado: Mapped[bool] = mapped_column(
        Boolean, default=False, nullable=False
    )
    fecha_recordatorio_proveedor_enviado: Mapped[datetime | None] = mapped_column(
        DateTime, nullable=True
    )
    fecha_inicio_preparacion: Mapped[datetime | None] = mapped_column(
        DateTime, nullable=True
    )
    created_at: Mapped[datetime | None] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime | None] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    transaccion = relationship("Transaccion", back_populates="entrega")
    recordatorios_historial = relationship(
        "RecordatorioEntrega",
        back_populates="entrega",
        cascade="all, delete-orphan",
    )
