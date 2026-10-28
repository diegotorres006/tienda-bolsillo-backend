from __future__ import annotations

from datetime import datetime
from uuid import UUID

from sqlalchemy import DateTime, ForeignKey, LargeBinary, String, text
from sqlalchemy.dialects.postgresql import UUID as PG_UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base


class ImagenTransferencia(Base):
    __tablename__ = "imagenes_transferencias_bancarias"
    id: Mapped[UUID] = mapped_column(
        PG_UUID(as_uuid=True),
        primary_key=True,
        server_default=text('uuid_generate_v4()')
    )
    contenido: Mapped[bytes] = mapped_column(LargeBinary, nullable=False)
    mime_type: Mapped[str] = mapped_column(
        String(30), nullable=False, server_default=text("'image/jpeg'")
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime, server_default=text("now()")
    )

    transaccion_id: Mapped[int | None] = mapped_column(
        ForeignKey("transacciones.id"), nullable=True
    )
    transaccion = relationship("Transaccion",
        back_populates="imagen", uselist=False
    )
