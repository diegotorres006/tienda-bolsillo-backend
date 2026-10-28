from __future__ import annotations

from datetime import datetime

from sqlalchemy import Enum, String
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base
from tdservice.app.models.enums import EstadoBancoEnum, TipoEntidadBancariaEnum


class Banco(Base):
    """Catálogo de bancos disponibles en el sistema."""

    __tablename__ = "bancos"

    id: Mapped[int] = mapped_column(primary_key=True)
    nombre_banco: Mapped[str] = mapped_column(String(150), nullable=False)
    codigo_banco: Mapped[str | None] = mapped_column(String(20), nullable=True)
    # Cooperativas y mutualistas solo ofrecen cuenta de Ahorros; solo un
    # Banco puede tener cuenta Corriente (ver widgets de registro/edición
    # de cuenta bancaria, que filtran el tipo de cuenta según este campo).
    tipo_entidad: Mapped[TipoEntidadBancariaEnum] = mapped_column(
        Enum(TipoEntidadBancariaEnum, name="tipo_entidad_bancaria_enum", create_type=False),
        nullable=False,
        default=TipoEntidadBancariaEnum.BANCO,
    )
    estado: Mapped[EstadoBancoEnum] = mapped_column(
        Enum(EstadoBancoEnum, name="estado_banco_enum", create_type=False),
        default=EstadoBancoEnum.ACTIVO,
    )
    created_at: Mapped[datetime | None] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime | None] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    cuentas: Mapped[list[Cuenta]] = relationship("Cuenta", back_populates="banco")
