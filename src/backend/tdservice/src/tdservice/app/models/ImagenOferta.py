from datetime import datetime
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


class ImagenOferta(Base):
    __tablename__ = "imagenes_oferta"

    id: Mapped[UUID] = mapped_column(
        PG_UUID(as_uuid=True),
        primary_key=True,
        server_default=text("uuid_generate_v4()"),
    )
    oferta_id: Mapped[int] = mapped_column(
        Integer,
        ForeignKey("ofertas.id", ondelete="CASCADE"),
        nullable=False,
    )
    # Posición elegida por el proveedor. La portada es la de orden más bajo.
    orden: Mapped[int] = mapped_column(
        SmallInteger, nullable=False, server_default=text("0")
    )
    contenido: Mapped[bytes] = mapped_column(LargeBinary, nullable=False)
    mime_type: Mapped[str] = mapped_column(
        String(30), nullable=False, server_default=text("'image/jpeg'")
    )
    created_at: Mapped[datetime] = mapped_column(DateTime, server_default=text("now()"))

    oferta: Mapped["Oferta"] = relationship(
        back_populates="imagenes", foreign_keys=[oferta_id]
    )

