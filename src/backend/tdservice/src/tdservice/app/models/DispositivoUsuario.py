from datetime import datetime

from sqlalchemy import ForeignKey, String, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base

MAX_DEVICES_PER_USER = 5


class DispositivoUsuario(Base):
    """
    Un dispositivo físico (token FCM) asociado a un usuario.
    Reemplaza el campo fcm_token único en Usuario para soportar
    múltiples dispositivos por cuenta. Máximo MAX_DEVICES_PER_USER.

    Un mismo fcm_token puede repetirse en varias filas de distintos
    usuario_id: varias cuentas guardadas en el mismo dispositivo físico
    pueden recibir llamadas/notificaciones ahí (ver selector "cambiar de
    cuenta"). Único por (usuario_id, fcm_token).
    """

    __tablename__ = "dispositivos_usuario"
    __table_args__ = (
        UniqueConstraint(
            "usuario_id", "fcm_token", name="uq_dispositivos_usuario_fcm_token"
        ),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    usuario_id: Mapped[int] = mapped_column(
        ForeignKey("usuarios.id", ondelete="CASCADE"), nullable=False, index=True
    )
    fcm_token: Mapped[str] = mapped_column(String(512), nullable=False)
    plataforma: Mapped[str] = mapped_column(
        String(20), nullable=False
    )  # android | ios | web
    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    usuario: Mapped["Usuario"] = relationship(back_populates="dispositivos")
