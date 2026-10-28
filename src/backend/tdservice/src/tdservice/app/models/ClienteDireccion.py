from datetime import datetime
from decimal import Decimal
from typing import TYPE_CHECKING

from sqlalchemy import Boolean, ForeignKey, Numeric, String, Text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base

if TYPE_CHECKING:
    from tdservice.app.models.Cliente import Cliente
    from tdservice.app.models.Direccion import Canton, Parroquia, Provincia
    from tdservice.app.models.Solicitud import Solicitud


class ClienteDireccion(Base):
    __tablename__ = "clientes_direcciones"

    id: Mapped[int] = mapped_column(primary_key=True)
    cliente_id: Mapped[int] = mapped_column(ForeignKey("clientes.id"), nullable=False)
    # El cliente marca el punto en el mapa; provincia/cantón/parroquia se
    # derivan de ahí por reverse geocoding y quedan en NULL si no resuelve.
    latitud: Mapped[Decimal | None] = mapped_column(Numeric(10, 8), nullable=True)
    longitud: Mapped[Decimal | None] = mapped_column(Numeric(11, 8), nullable=True)
    provincia_id: Mapped[int | None] = mapped_column(
        ForeignKey("provincias.id"), nullable=True
    )
    canton_id: Mapped[int | None] = mapped_column(
        ForeignKey("cantones.id"), nullable=True
    )
    parroquia_id: Mapped[int | None] = mapped_column(
        ForeignKey("parroquias.id"), nullable=True
    )
    calle_principal: Mapped[str | None] = mapped_column(String(150), nullable=True)
    calle_secundaria: Mapped[str | None] = mapped_column(String(150), nullable=True)
    numero_casa: Mapped[str | None] = mapped_column(String(20), nullable=True)
    referencia: Mapped[str] = mapped_column(Text, nullable=False)
    es_principal: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    cliente: Mapped["Cliente"] = relationship(back_populates="clientes_direcciones")
    provincia: Mapped["Provincia"] = relationship()
    canton: Mapped["Canton"] = relationship()
    parroquia: Mapped["Parroquia"] = relationship()
    solicitudes: Mapped[list["Solicitud"]] = relationship(
        back_populates="cliente_direccion"
    )

    @property
    def tiene_ubicacion(self) -> bool:
        """Direcciones creadas antes de la migración 078 no tienen punto en el
        mapa; la app las marca como "sin ubicar" y pide ubicarlas al usarlas."""
        return self.latitud is not None and self.longitud is not None

    @property
    def provincia_nombre(self) -> str:
        return self.provincia.nombre if self.provincia else ""

    @property
    def canton_nombre(self) -> str:
        return self.canton.nombre if self.canton else ""

    @property
    def parroquia_nombre(self) -> str:
        return self.parroquia.nombre if self.parroquia else ""
