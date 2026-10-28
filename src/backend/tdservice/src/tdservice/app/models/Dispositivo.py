from datetime import datetime
from uuid import UUID as PyUUID

from sqlalchemy import String, text
from sqlalchemy.dialects.postgresql import UUID as PG_UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base


class Dispositivo(Base):
    """
    Una instalación física de la app, identificada por un device_id
    estable generado por el cliente -- independiente del token FCM, que
    puede rotar (`fcm_token_actual` se actualiza in-place) sin perder la
    identidad del dispositivo. Ver CuentaDispositivo para qué cuentas
    están activas en él ahora mismo.
    """

    __tablename__ = "dispositivos"

    device_id: Mapped[PyUUID] = mapped_column(
        PG_UUID(as_uuid=True),
        primary_key=True,
        server_default=text("gen_random_uuid()"),
    )
    plataforma: Mapped[str] = mapped_column(
        String(20), nullable=False
    )  # android | ios | web
    fcm_token_actual: Mapped[str | None] = mapped_column(String(512), unique=True)
    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    cuentas: Mapped[list["CuentaDispositivo"]] = relationship(
        back_populates="dispositivo", cascade="all, delete-orphan"
    )
