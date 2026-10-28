from datetime import datetime
from decimal import Decimal
from typing import TYPE_CHECKING

from sqlalchemy import (
    Boolean,
    Enum,
    ForeignKey,
    Numeric,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base
from tdservice.app.models.enums import (
    EstadoCatalogoGeograficoEnum,
    EstadoDireccionEnum,
    TipoDireccionEnum,
)

if TYPE_CHECKING:
    from tdservice.app.models.Cliente import Cliente
    from tdservice.app.models.Proveedor import LocalProveedor, Proveedor


class Provincia(Base):
    __tablename__ = "provincias"

    id: Mapped[int] = mapped_column(primary_key=True)
    nombre: Mapped[str] = mapped_column(String(50), nullable=False)
    codigo_dpa: Mapped[str] = mapped_column(String(2), nullable=False, unique=True)
    estado: Mapped[EstadoCatalogoGeograficoEnum] = mapped_column(
        Enum(EstadoCatalogoGeograficoEnum, name="estado_catalogo_geografico_enum", create_type=False),
        default=EstadoCatalogoGeograficoEnum.ACTIVO,
    )
    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    cantones: Mapped[list["Canton"]] = relationship(back_populates="provincia")


class Canton(Base):
    __tablename__ = "cantones"
    __table_args__ = (UniqueConstraint("provincia_id", "codigo_dpa"),)

    id: Mapped[int] = mapped_column(primary_key=True)
    provincia_id: Mapped[int] = mapped_column(
        ForeignKey("provincias.id"), nullable=False
    )
    nombre: Mapped[str] = mapped_column(String(50), nullable=False)
    codigo_dpa: Mapped[str] = mapped_column(String(2), nullable=False)
    estado: Mapped[EstadoCatalogoGeograficoEnum] = mapped_column(
        Enum(EstadoCatalogoGeograficoEnum, name="estado_catalogo_geografico_enum", create_type=False),
        default=EstadoCatalogoGeograficoEnum.ACTIVO,
    )
    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    provincia: Mapped["Provincia"] = relationship(back_populates="cantones")
    parroquias: Mapped[list["Parroquia"]] = relationship(back_populates="canton")


class Parroquia(Base):
    __tablename__ = "parroquias"
    __table_args__ = (UniqueConstraint("canton_id", "codigo_dpa"),)

    id: Mapped[int] = mapped_column(primary_key=True)
    canton_id: Mapped[int] = mapped_column(ForeignKey("cantones.id"), nullable=False)
    nombre: Mapped[str] = mapped_column(String(50), nullable=False)
    codigo_dpa: Mapped[str] = mapped_column(String(2), nullable=False)
    estado: Mapped[EstadoCatalogoGeograficoEnum] = mapped_column(
        Enum(EstadoCatalogoGeograficoEnum, name="estado_catalogo_geografico_enum", create_type=False),
        default=EstadoCatalogoGeograficoEnum.ACTIVO,
    )
    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    canton: Mapped["Canton"] = relationship(back_populates="parroquias")


class Direccion(Base):
    __tablename__ = "direcciones"

    id: Mapped[int] = mapped_column(primary_key=True)
    cliente_id: Mapped[int | None] = mapped_column(ForeignKey("clientes.id"))
    proveedor_id: Mapped[int | None] = mapped_column(ForeignKey("proveedores.id"))
    partner_id: Mapped[int | None] = mapped_column()  # FK a partners (no mapeado)
    local_proveedor_id: Mapped[int | None] = mapped_column(
        ForeignKey("locales_proveedor.id")
    )
    tipo_direccion: Mapped[TipoDireccionEnum] = mapped_column(
        Enum(TipoDireccionEnum, name="tipo_direccion_enum", create_type=False),
        nullable=False,
    )
    provincia_id: Mapped[int | None] = mapped_column(ForeignKey("provincias.id"))
    canton_id: Mapped[int | None] = mapped_column(ForeignKey("cantones.id"))
    parroquia_id: Mapped[int | None] = mapped_column(ForeignKey("parroquias.id"))
    zona: Mapped[str | None] = mapped_column(String(100))
    barrio: Mapped[str | None] = mapped_column(String(100))
    sector: Mapped[str | None] = mapped_column(String(100))
    lotizacion: Mapped[str | None] = mapped_column(String(100))
    edificio: Mapped[str | None] = mapped_column(String(100))
    avenida_principal: Mapped[str | None] = mapped_column(String(150))
    avenida_secundaria: Mapped[str | None] = mapped_column(String(150))
    numero_casa: Mapped[str | None] = mapped_column(String(20))
    # Nullable desde el registro de proveedor por niveles (migración 096):
    # el pin mínimo de N0 no captura punto de referencia, se completa
    # junto con el resto de la dirección en N1 o después.
    referencia: Mapped[str | None] = mapped_column(Text)
    detalles: Mapped[str | None] = mapped_column(Text)
    latitud: Mapped[Decimal] = mapped_column(Numeric(10, 8), nullable=False)
    longitud: Mapped[Decimal] = mapped_column(Numeric(11, 8), nullable=False)
    coordenada_google_maps: Mapped[str | None] = mapped_column(Text)
    es_principal: Mapped[bool] = mapped_column(Boolean, default=False)
    estado: Mapped[EstadoDireccionEnum] = mapped_column(
        Enum(EstadoDireccionEnum, name="estado_direccion_enum", create_type=False),
        default=EstadoDireccionEnum.ACTIVO,
    )
    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    cliente: Mapped["Cliente | None"] = relationship(back_populates="direcciones")
    proveedor: Mapped["Proveedor | None"] = relationship(
        back_populates="direcciones"
    )
    local_proveedor: Mapped["LocalProveedor | None"] = relationship(
        back_populates="direcciones"
    )
    provincia: Mapped["Provincia | None"] = relationship()
    canton: Mapped["Canton | None"] = relationship()
    parroquia: Mapped["Parroquia | None"] = relationship()
