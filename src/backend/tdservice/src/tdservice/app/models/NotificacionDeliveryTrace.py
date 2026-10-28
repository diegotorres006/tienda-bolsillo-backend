from datetime import datetime
from uuid import UUID as PyUUID

from sqlalchemy import Boolean, DateTime, ForeignKey, String, Text
from sqlalchemy.dialects.postgresql import UUID as PG_UUID
from sqlalchemy.orm import Mapped, mapped_column

from tdservice.app.core.database import Base


class NotificacionDeliveryTrace(Base):
    """Instrumentación TEMPORAL de diagnóstico (ver investigación de delay
    de notificaciones push): una fila por (mensaje, dispositivo) enviado
    desde NotificationService.send_to_users, con los timestamps de cada
    tramo del pipeline backend -> FCM -> dispositivo -> banner.

    El backend llena las columnas *_backend*/fcm_* al enviar; el cliente
    Flutter completa el resto vía PATCH /fcm/delivery-trace, correlacionado
    por fcm_message_id (el mismo id que FCM entrega como
    RemoteMessage.messageId).

    No es parte del dominio del producto -- eliminable (tabla + modelo)
    una vez confirmada la causa raíz del delay.
    """

    __tablename__ = "notificacion_delivery_trace"

    id: Mapped[int] = mapped_column(primary_key=True)

    fcm_message_id: Mapped[str | None] = mapped_column(String(255), index=True)
    usuario_id: Mapped[int | None] = mapped_column(
        ForeignKey("usuarios.id", ondelete="SET NULL")
    )
    device_id: Mapped[PyUUID | None] = mapped_column(
        PG_UUID(as_uuid=True), ForeignKey("dispositivos.device_id", ondelete="SET NULL")
    )
    notif_type: Mapped[str] = mapped_column(String(50), nullable=False, default="")

    # Tramo backend -> FCM
    created_at_backend: Mapped[datetime] = mapped_column(DateTime, nullable=False)
    sent_to_fcm_at: Mapped[datetime] = mapped_column(DateTime, nullable=False)
    fcm_response_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    fcm_success: Mapped[bool | None] = mapped_column(Boolean, nullable=True)
    fcm_error: Mapped[str | None] = mapped_column(Text, nullable=True)

    # Tramo FCM -> dispositivo -> banner (reportado por el cliente)
    received_by_flutter_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    local_notification_show_called_at: Mapped[datetime | None] = mapped_column(
        DateTime, nullable=True
    )
    app_state: Mapped[str | None] = mapped_column(String(20), nullable=True)
    battery_optimization_exempt: Mapped[bool | None] = mapped_column(Boolean, nullable=True)
    client_os_version: Mapped[str | None] = mapped_column(String(100), nullable=True)
    client_reported_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)

    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
