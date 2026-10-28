from datetime import datetime
from typing import Any

from sqlalchemy import ForeignKey, String
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base


class ParametroSistema(Base):
    __tablename__ = "parametros_sistema"

    id: Mapped[int] = mapped_column(primary_key=True)
    clave: Mapped[str] = mapped_column(String(100), unique=True, nullable=False)
    valor: Mapped[Any] = mapped_column(JSONB, nullable=False)
    descripcion: Mapped[str | None] = mapped_column(String(255))
    actualizado_por_usuario_id: Mapped[int | None] = mapped_column(
        ForeignKey("usuarios.id"), nullable=True
    )

    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    actualizado_por: Mapped["Usuario | None"] = relationship(
        foreign_keys=[actualizado_por_usuario_id]
    )
