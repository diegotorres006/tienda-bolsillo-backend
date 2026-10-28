from datetime import datetime
from uuid import UUID as PyUUID

from sqlalchemy import Boolean, ForeignKey, UniqueConstraint
from sqlalchemy.dialects.postgresql import UUID as PG_UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base


class CuentaDispositivo(Base):
    """
    Asociación activa/inactiva entre una cuenta y un dispositivo -- fuente
    de verdad de "qué cuenta está en sesión ahora mismo en este
    dispositivo". Reemplaza la inferencia implícita que hoy vive solo en
    DispositivoUsuario, que permitía que cuentas ya no activas en un
    dispositivo compartido siguieran recibiendo notificaciones que no les
    correspondían (ofertas, chat, pagos -- no solo llamadas). El envío de
    push debe filtrar por activo = True.
    """

    __tablename__ = "cuenta_dispositivo"
    __table_args__ = (
        UniqueConstraint("usuario_id", "device_id", name="uq_cuenta_dispositivo"),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    usuario_id: Mapped[int] = mapped_column(
        ForeignKey("usuarios.id", ondelete="CASCADE"), nullable=False, index=True
    )
    device_id: Mapped[PyUUID] = mapped_column(
        PG_UUID(as_uuid=True),
        ForeignKey("dispositivos.device_id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    activo: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    usuario: Mapped["Usuario"] = relationship(back_populates="cuentas_dispositivo")
    dispositivo: Mapped["Dispositivo"] = relationship(back_populates="cuentas")
