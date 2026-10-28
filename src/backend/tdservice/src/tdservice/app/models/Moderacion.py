"""
Moderación de chat: bloqueo entre usuarios y reportes de abuso.

Independiente del estado ACTIVA/BLOQUEADA de `Conversacion` (ese es un
bloqueo de ciclo de vida del pedido, no una decisión del usuario).
"""

from datetime import datetime
from typing import TYPE_CHECKING

from sqlalchemy import (
    BigInteger,
    CheckConstraint,
    DateTime,
    ForeignKey,
    Integer,
    String,
    Text,
    UniqueConstraint,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base

if TYPE_CHECKING:
    from tdservice.app.models.Usuario import Usuario


class BloqueoUsuario(Base):
    __tablename__ = "bloqueos_usuario"

    __table_args__ = (
        UniqueConstraint("usuario_id", "bloqueado_usuario_id", name="uq_bloqueo_usuario"),
        CheckConstraint("usuario_id <> bloqueado_usuario_id", name="chk_bloqueo_no_autobloqueo"),
    )

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    usuario_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("usuarios.id", ondelete="CASCADE"), nullable=False, index=True
    )
    bloqueado_usuario_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("usuarios.id", ondelete="CASCADE"), nullable=False, index=True
    )
    conversacion_id: Mapped[int | None] = mapped_column(
        BigInteger, ForeignKey("conversaciones.id", ondelete="SET NULL"), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )

    usuario: Mapped["Usuario"] = relationship("Usuario", foreign_keys=[usuario_id])
    bloqueado: Mapped["Usuario"] = relationship("Usuario", foreign_keys=[bloqueado_usuario_id])


class ReporteUsuario(Base):
    __tablename__ = "reportes_usuario"

    __table_args__ = (
        CheckConstraint(
            "motivo IN ('ACOSO_O_LENGUAJE_ABUSIVO', 'ESTAFA_O_FRAUDE', "
            "'CONTENIDO_INAPROPIADO', 'SPAM', 'OTRO')",
            name="chk_reporte_motivo",
        ),
        CheckConstraint(
            "reportante_usuario_id <> reportado_usuario_id", name="chk_reporte_no_autoreporte"
        ),
        CheckConstraint(
            "origen IN ('REPORTE', 'BLOQUEO_EN_TRANSACCION')", name="chk_reporte_origen"
        ),
    )

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    reportante_usuario_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("usuarios.id", ondelete="CASCADE"), nullable=False, index=True
    )
    reportado_usuario_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("usuarios.id", ondelete="CASCADE"), nullable=False, index=True
    )
    conversacion_id: Mapped[int | None] = mapped_column(
        BigInteger, ForeignKey("conversaciones.id", ondelete="SET NULL"), nullable=True
    )
    # La transacción que estaba en curso entre las dos partes, si la había.
    transaccion_id: Mapped[int | None] = mapped_column(
        Integer, ForeignKey("transacciones.id", ondelete="SET NULL"), nullable=True
    )
    motivo: Mapped[str] = mapped_column(String(30), nullable=False)
    descripcion: Mapped[str | None] = mapped_column(Text, nullable=True)
    # REPORTE (a mano) | BLOQUEO_EN_TRANSACCION (generado por el sistema)
    origen: Mapped[str] = mapped_column(
        String(30), nullable=False, default="REPORTE", server_default="REPORTE"
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )

    reportante: Mapped["Usuario"] = relationship("Usuario", foreign_keys=[reportante_usuario_id])
    reportado: Mapped["Usuario"] = relationship("Usuario", foreign_keys=[reportado_usuario_id])
