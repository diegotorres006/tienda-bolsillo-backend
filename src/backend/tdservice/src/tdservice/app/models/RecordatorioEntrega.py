import enum
from datetime import datetime

from sqlalchemy import DateTime, ForeignKey, String, Text, UniqueConstraint
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base


class DestinatarioRecordatorio(str, enum.Enum):
    CLIENTE = "CLIENTE"
    PROVEEDOR = "PROVEEDOR"


class TipoRecordatorioEntrega(str, enum.Enum):
    DELIVERY_CONFIRMATION_REMINDER_CLIENT = "DELIVERY_CONFIRMATION_REMINDER_CLIENT"
    DELIVERY_PREPARATION_REMINDER_PROVIDER = "DELIVERY_PREPARATION_REMINDER_PROVIDER"


class RecordatorioEntrega(Base):
    __tablename__ = "recordatorios_entrega"
    __table_args__ = (
        UniqueConstraint(
            "entrega_id",
            "destinatario",
            "tipo_recordatorio",
            "ventana_inicio",
            name="uq_recordatorios_entrega_window",
        ),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    entrega_id: Mapped[int] = mapped_column(
        ForeignKey("entregas.id", ondelete="CASCADE"), nullable=False, index=True
    )
    transaccion_id: Mapped[int | None] = mapped_column(
        ForeignKey("transacciones.id", ondelete="SET NULL"), nullable=True
    )
    usuario_id: Mapped[int] = mapped_column(
        ForeignKey("usuarios.id", ondelete="CASCADE"), nullable=False, index=True
    )
    destinatario: Mapped[str] = mapped_column(String(20), nullable=False)
    tipo_recordatorio: Mapped[str] = mapped_column(String(80), nullable=False)
    metodo_entrega: Mapped[str | None] = mapped_column(String(30), nullable=True)
    estado_entrega: Mapped[str | None] = mapped_column(String(40), nullable=True)
    ventana_inicio: Mapped[datetime] = mapped_column(DateTime, nullable=False)
    ventana_fin: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    title: Mapped[str] = mapped_column(String(255), nullable=False)
    body: Mapped[str] = mapped_column(Text, nullable=False)
    payload: Mapped[dict | None] = mapped_column(JSONB, nullable=True)
    canal: Mapped[str] = mapped_column(String(20), nullable=False, default="FCM")
    enviado_at: Mapped[datetime] = mapped_column(default=datetime.now)
    created_at: Mapped[datetime] = mapped_column(default=datetime.now)

    entrega = relationship("Entrega", back_populates="recordatorios_historial")
    usuario = relationship("Usuario")
