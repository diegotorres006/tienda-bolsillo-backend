from __future__ import annotations

from datetime import datetime

from sqlalchemy import ForeignKey, String
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base


class Transferencia(Base):
    """Registro de una transferencia bancaria vinculada a una transacción."""

    __tablename__ = "transferencias"

    id: Mapped[int] = mapped_column(primary_key=True)
    cuenta_origen_id: Mapped[int | None] = mapped_column(
        ForeignKey("cuentas.id"), nullable=True
    )
    cuenta_destino_id: Mapped[int] = mapped_column(
        ForeignKey("cuentas.id"), nullable=False
    )
    transaccion_id: Mapped[int | None] = mapped_column(
        ForeignKey("transacciones.id"), nullable=True
    )
    referencia: Mapped[str | None] = mapped_column(String(255), nullable=True)
    fecha_transferencia: Mapped[datetime | None] = mapped_column(
        default=datetime.now
    )

    cuenta_origen = relationship(
        "Cuenta",
        foreign_keys=[cuenta_origen_id],
        back_populates="transferencias_origen",
    )
    cuenta_destino = relationship(
        "Cuenta",
        foreign_keys=[cuenta_destino_id],
        back_populates="transferencias_destino",
    )
    transaccion = relationship(
        "Transaccion", back_populates="transferencias"
    )
