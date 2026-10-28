from datetime import datetime
from typing import TYPE_CHECKING

from sqlalchemy import ARRAY, Enum, ForeignKey, Integer, String, Text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base
from tdservice.app.models.enums import AspectoCalificacionEnum

if TYPE_CHECKING:
    from tdservice.app.models.Usuario import Usuario


class CalificacionApp(Base):
    """
    Modelo para calificaciones de la aplicación.
    Permite a usuarios registrados calificar y comentar aspectos de la app.
    """

    __tablename__ = "calificaciones_app"

    id: Mapped[int] = mapped_column(primary_key=True)
    usuario_id: Mapped[int] = mapped_column(ForeignKey("usuarios.id"), nullable=False)
    transaccion_id: Mapped[int | None] = mapped_column(
        ForeignKey("transacciones.id")
    )
    puntuacion: Mapped[int] = mapped_column(Integer, nullable=False)
    comentario: Mapped[str | None] = mapped_column(Text)
    tags: Mapped[list[str] | None] = mapped_column(ARRAY(String))
    aspecto_evaluado: Mapped[AspectoCalificacionEnum] = mapped_column(
        Enum(AspectoCalificacionEnum, name="aspecto_calificacion", create_type=False),
        default=AspectoCalificacionEnum.EXPERIENCIA_GENERAL,
    )
    created_at: Mapped[datetime] = mapped_column(default=datetime.now)

    usuario: Mapped["Usuario"] = relationship(back_populates="calificaciones_app")
