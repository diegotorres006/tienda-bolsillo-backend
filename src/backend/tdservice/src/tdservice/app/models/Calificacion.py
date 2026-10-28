from datetime import datetime
from typing import TYPE_CHECKING

from sqlalchemy import ARRAY, Boolean, ForeignKey, Integer, String, Text, text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base

if TYPE_CHECKING:
    from tdservice.app.models.Transaccion import Transaccion
    from tdservice.app.models.Usuario import Usuario


class Calificacion(Base):
    """Modelo para calificaciones entre usuarios dentro de una transacción."""

    __tablename__ = "calificaciones"

    id: Mapped[int] = mapped_column(primary_key=True)
    evaluador_id: Mapped[int] = mapped_column(ForeignKey("usuarios.id"), nullable=False)
    evaluado_id: Mapped[int] = mapped_column(ForeignKey("usuarios.id"), nullable=False)
    transaccion_id: Mapped[int | None] = mapped_column(
        ForeignKey("transacciones.id")
    )
    puntuacion: Mapped[int] = mapped_column(Integer, nullable=False)
    comentario: Mapped[str | None] = mapped_column(Text)
    tags: Mapped[list[str] | None] = mapped_column(ARRAY(String))
    # Oculta hasta que la contraparte también califique (o venza el plazo):
    # si se viera al instante, quien califica segundo respondería a su nota.
    revelada: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default=text("false")
    )
    fecha_revelacion: Mapped[datetime | None] = mapped_column(nullable=True)
    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    evaluador: Mapped["Usuario"] = relationship(
        foreign_keys=[evaluador_id],
        back_populates="calificaciones_emitidas",
    )
    evaluado: Mapped["Usuario"] = relationship(
        foreign_keys=[evaluado_id],
        back_populates="calificaciones_recibidas",
    )
    transaccion: Mapped["Transaccion | None"] = relationship()
