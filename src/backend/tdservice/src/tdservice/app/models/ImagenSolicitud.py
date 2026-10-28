from __future__ import annotations

from datetime import datetime
from typing import TYPE_CHECKING
from uuid import UUID

from sqlalchemy import (
    DateTime,
    ForeignKey,
    Integer,
    LargeBinary,
    SmallInteger,
    String,
    text,
)
from sqlalchemy.dialects.postgresql import UUID as PG_UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base

if TYPE_CHECKING:
    from tdservice.app.models.Solicitud import Solicitud


class ImagenSolicitud(Base):
    __tablename__ = "imagenes_solicitudes"

    id: Mapped[UUID] = mapped_column(
        PG_UUID(as_uuid=True),
        primary_key=True,
        server_default=text("uuid_generate_v4()"),
    )
    solicitud_id: Mapped[int] = mapped_column(
        Integer,
        ForeignKey("solicitudes.id", ondelete="CASCADE"),
        nullable=False,
    )
    # Posición elegida por el cliente. La portada es la de orden más bajo.
    orden: Mapped[int] = mapped_column(
        SmallInteger, nullable=False, server_default=text("0")
    )
    contenido: Mapped[bytes] = mapped_column(LargeBinary, nullable=False)
    mime_type: Mapped[str] = mapped_column(
        String(30), nullable=False, server_default=text("'image/jpeg'")
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime, server_default=text("now()")
    )

    solicitud: Mapped[Solicitud] = relationship(
        back_populates="imagenes", foreign_keys=[solicitud_id]
    )
