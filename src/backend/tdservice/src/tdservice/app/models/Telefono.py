from datetime import datetime
from typing import TYPE_CHECKING

from sqlalchemy import Boolean, Enum, ForeignKey, String
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base
from tdservice.app.models.enums import EstadoTelefonoEnum, TipoTelefonoEnum

if TYPE_CHECKING:
    from tdservice.app.models.Cliente import Cliente
    from tdservice.app.models.Proveedor import LocalProveedor, Proveedor


class Telefono(Base):
    __tablename__ = "telefonos"

    id: Mapped[int] = mapped_column(primary_key=True)
    cliente_id: Mapped[int | None] = mapped_column(ForeignKey("clientes.id"))
    proveedor_id: Mapped[int | None] = mapped_column(ForeignKey("proveedores.id"))
    partner_id: Mapped[int | None] = mapped_column()  # FK a partners (no mapeado)
    local_proveedor_id: Mapped[int | None] = mapped_column(
        ForeignKey("locales_proveedor.id")
    )
    tipo_telefono: Mapped[TipoTelefonoEnum] = mapped_column(
        Enum(TipoTelefonoEnum, name="tipo_telefono_enum", create_type=False),
        nullable=False,
    )
    numero: Mapped[str] = mapped_column(String(20), nullable=False)
    extension: Mapped[str | None] = mapped_column(String(10))
    verificado: Mapped[bool] = mapped_column(Boolean, default=False)
    fecha_verificacion: Mapped[datetime | None] = mapped_column()
    estado: Mapped[EstadoTelefonoEnum] = mapped_column(
        Enum(EstadoTelefonoEnum, name="estado_telefono_enum", create_type=False),
        default=EstadoTelefonoEnum.ACTIVO,
    )
    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    cliente: Mapped["Cliente | None"] = relationship(back_populates="telefonos")
    proveedor: Mapped["Proveedor | None"] = relationship(back_populates="telefonos")
    local_proveedor: Mapped["LocalProveedor | None"] = relationship(
        back_populates="telefonos"
    )
