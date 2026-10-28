import enum
import uuid
from datetime import datetime

from sqlalchemy import Enum as SAEnum
from sqlalchemy import ForeignKey, String
from sqlalchemy.dialects.postgresql import UUID as PG_UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base


class EstadoLlamada(str, enum.Enum):
    CALLING = "calling"         # cliente inició, enviando FCM
    RINGING = "ringing"         # FCM enviado, proveedor timbrando
    CONNECTING = "connecting"   # proveedor aceptó, tokens generados
    ACTIVE = "active"           # ambos en canal Agora
    REJECTED = "rejected"       # proveedor rechazó
    TIMEOUT = "timeout"         # no hubo respuesta en 30 s
    ENDED = "ended"             # llamada finalizada normalmente


# Estados que bloquean iniciar una nueva llamada entre el mismo par
ESTADOS_ACTIVOS = {
    EstadoLlamada.CALLING,
    EstadoLlamada.RINGING,
    EstadoLlamada.CONNECTING,
    EstadoLlamada.ACTIVE,
}


class Llamada(Base):
    __tablename__ = "llamadas"

    id: Mapped[int] = mapped_column(primary_key=True)
    call_id: Mapped[uuid.UUID] = mapped_column(
        PG_UUID(as_uuid=True),
        unique=True,
        nullable=False,
        default=uuid.uuid4,
    )
    cliente_id: Mapped[int] = mapped_column(
        ForeignKey("clientes.id"), nullable=False, index=True
    )
    proveedor_id: Mapped[int] = mapped_column(
        ForeignKey("proveedores.id"), nullable=False, index=True
    )
    estado: Mapped[EstadoLlamada] = mapped_column(
        SAEnum(
            EstadoLlamada,
            name="estado_llamada",
            create_type=False,
            values_callable=lambda x: [e.value for e in x],
        ),
        nullable=False,
        default=EstadoLlamada.CALLING,
        index=True,
    )
    canal_agora: Mapped[str | None] = mapped_column(String(255))
    # Dispositivo del proveedor que respondió la llamada
    dispositivo_respondio_id: Mapped[int | None] = mapped_column(
        ForeignKey("dispositivos_usuario.id", ondelete="SET NULL")
    )
    # Enlace con el chat (opcional, solo si la llamada se originó desde un chat)
    conversacion_id: Mapped[int | None] = mapped_column(
        ForeignKey("conversaciones.id", ondelete="SET NULL"), nullable=True
    )
    chat_mensaje_id: Mapped[int | None] = mapped_column(
        ForeignKey("mensajes.id", ondelete="SET NULL"), nullable=True
    )
    iniciada_at: Mapped[datetime] = mapped_column(default=datetime.now)
    timbrado_at: Mapped[datetime | None] = mapped_column()
    aceptada_at: Mapped[datetime | None] = mapped_column()
    finalizada_at: Mapped[datetime | None] = mapped_column()
    # ended | rejected | timeout | error
    razon_fin: Mapped[str | None] = mapped_column(String(50))
    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    cliente: Mapped["Cliente"] = relationship(foreign_keys=[cliente_id])
    proveedor: Mapped["Proveedor"] = relationship(foreign_keys=[proveedor_id])
    dispositivo_respondio: Mapped["DispositivoUsuario | None"] = relationship()
