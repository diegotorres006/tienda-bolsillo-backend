from datetime import date, datetime
from typing import TYPE_CHECKING
from uuid import UUID

from sqlalchemy import Boolean, Date, Enum, ForeignKey, Integer, String, text
from sqlalchemy.dialects.postgresql import UUID as PG_UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base
from tdservice.app.models.enums import (
    EstadoLocalEnum,
    EstadoProveedorEnum,
    SexoEnum,
    TipoLocalEnum,
    TipoPersonaEnum,
)
from tdservice.app.utils.local_info import (
    build_address_summary,
    get_active_local_address,
)

if TYPE_CHECKING:
    from tdservice.app.models.Direccion import Direccion


class Proveedor(Base):
    __tablename__ = "proveedores"

    id: Mapped[int] = mapped_column(primary_key=True)
    usuario_id: Mapped[int] = mapped_column(
        ForeignKey("usuarios.id"), unique=True, nullable=False
    )
    # Nullable desde la migración 097: se movió a Nivel 1 (se declara junto
    # con RUC/cédula, no en el registro mínimo de Nivel 0).
    tipo_persona: Mapped[TipoPersonaEnum | None] = mapped_column(
        Enum(TipoPersonaEnum, name="tipo_persona_enum", create_type=False),
    )
    # Nullable desde el registro por niveles (migración 096): N0 no pide
    # RUC todavía, se completa en N1. Postgres permite múltiples NULL en
    # una columna UNIQUE, así que la constraint no se relaja.
    ruc: Mapped[str | None] = mapped_column(String(13), unique=True)
    # unique=True (migración 112): mismo criterio que ruc -- Postgres
    # permite múltiples NULL, así que Nivel 0 sin cédula no se ve afectado.
    cedula: Mapped[str | None] = mapped_column(String(10), unique=True)
    codigo_proveedor: Mapped[str] = mapped_column(
        String(20), unique=True, nullable=False
    )
    nombre_comercial: Mapped[str | None] = mapped_column(String(255))
    razon_social: Mapped[str | None] = mapped_column(String(255))
    # El incumplimiento de confirmación no deja rastro en la oferta (al
    # expirar vuelve a ACTIVO y se limpia el vencimiento), así que se cuenta
    # acá: es la señal más directa de si el negocio responde.
    pedidos_no_confirmados: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default=text("0")
    )
    # Si está activo, los pedidos que le reserven quedan confirmados de una vez
    # y el cliente puede pagar sin esperar. Arranca en True para no cambiar el
    # comportamiento previo a la confirmación manual.
    acepta_pedidos_automaticamente: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=True, server_default=text("true")
    )
    primer_nombre_representante: Mapped[str | None] = mapped_column(String(30))
    segundo_nombre_representante: Mapped[str | None] = mapped_column(String(30))
    apellido_paterno_representante: Mapped[str | None] = mapped_column(String(30))
    apellido_materno_representante: Mapped[str | None] = mapped_column(String(30))
    fecha_nacimiento_representante: Mapped[date | None] = mapped_column(Date)
    sexo_representante: Mapped[SexoEnum | None] = mapped_column(
        Enum(SexoEnum, name="sexo_enum", create_type=False)
    )
    fecha_inicio_actividad_comercial: Mapped[date | None] = mapped_column(Date)
    vendedor_asignado: Mapped[str | None] = mapped_column(String(100))
    fecha_verificacion: Mapped[datetime | None] = mapped_column()
    verificado_por: Mapped[int | None] = mapped_column(ForeignKey("usuarios.id"))
    estado: Mapped[EstadoProveedorEnum] = mapped_column(
        Enum(EstadoProveedorEnum, name="estado_proveedor_enum", create_type=False),
        default=EstadoProveedorEnum.PENDIENTE,
    )
    foto_perfil_id: Mapped[UUID | None] = mapped_column(
        PG_UUID(as_uuid=True), ForeignKey("imagenes.id"), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    usuario: Mapped["Usuario"] = relationship(
        back_populates="proveedor", foreign_keys=[usuario_id]
    )
    verificador: Mapped["Usuario | None"] = relationship(
        foreign_keys=[verificado_por]
    )
    telefonos: Mapped[list["Telefono"]] = relationship(back_populates="proveedor")
    direcciones: Mapped[list["Direccion"]] = relationship(back_populates="proveedor")
    locales: Mapped[list["LocalProveedor"]] = relationship(back_populates="proveedor")
    documentos: Mapped[list["Documento"]] = relationship(back_populates="proveedor")
    ofertas: Mapped[list["Oferta"]] = relationship(back_populates="proveedor")
    categorias: Mapped[list["Categoria"]] = relationship(
        "Categoria",
        secondary="proveedor_categoria",
        back_populates="proveedores",
    )
    foto_perfil: Mapped["Imagen | None"] = relationship("Imagen", foreign_keys=[foto_perfil_id])
    suscripciones: Mapped[list["SuscripcionNegocio"]] = relationship(back_populates="proveedor")


class LocalProveedor(Base):
    __tablename__ = "locales_proveedor"

    id: Mapped[int] = mapped_column(primary_key=True)
    proveedor_id: Mapped[int] = mapped_column(
        ForeignKey("proveedores.id"), nullable=False
    )
    matriz_id: Mapped[int | None] = mapped_column(ForeignKey("locales_proveedor.id"))
    tipo_local: Mapped[TipoLocalEnum] = mapped_column(
        Enum(TipoLocalEnum, name="tipo_local_enum", create_type=False),
        nullable=False,
    )
    codigo_local: Mapped[str] = mapped_column(String(20), unique=True, nullable=False)
    nombre_local: Mapped[str | None] = mapped_column(String(100))
    activo_recibir_solicitudes: Mapped[bool] = mapped_column(Boolean, default=True)
    estado: Mapped[EstadoLocalEnum] = mapped_column(
        Enum(EstadoLocalEnum, name="estado_local_enum", create_type=False),
        default=EstadoLocalEnum.ACTIVO,
    )
    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    proveedor: Mapped["Proveedor"] = relationship(back_populates="locales")
    suscripcion: Mapped["SuscripcionNegocio | None"] = relationship(back_populates="local", uselist=False)
    matriz: Mapped["LocalProveedor | None"] = relationship(
        back_populates="sucursales", remote_side=[id]
    )
    sucursales: Mapped[list["LocalProveedor"]] = relationship(back_populates="matriz")
    telefonos: Mapped[list["Telefono"]] = relationship(back_populates="local_proveedor")
    direcciones: Mapped[list["Direccion"]] = relationship(
        back_populates="local_proveedor"
    )
    ofertas: Mapped[list["Oferta"]] = relationship(back_populates="local")
    miembro: Mapped["Usuario | None"] = relationship(
        back_populates="local_operado",
        foreign_keys="Usuario.local_operado_id",
        uselist=False,
    )


    @property
    def _direccion_activa(self) -> "Direccion | None":
        return get_active_local_address(self)

    @property
    def direccion_resumida(self) -> str | None:
        return build_address_summary(self._direccion_activa)

    @property
    def latitud(self) -> float | None:
        d = self._direccion_activa
        return float(d.latitud) if d and d.latitud is not None else None

    @property
    def longitud(self) -> float | None:
        d = self._direccion_activa
        return float(d.longitud) if d and d.longitud is not None else None

    @property
    def avenida_principal(self) -> str | None:
        d = self._direccion_activa
        return d.avenida_principal if d else None

    @property
    def avenida_secundaria(self) -> str | None:
        d = self._direccion_activa
        return d.avenida_secundaria if d else None

    @property
    def numero_casa(self) -> str | None:
        d = self._direccion_activa
        return d.numero_casa if d else None

    @property
    def referencia(self) -> str | None:
        d = self._direccion_activa
        return d.referencia if d else None

    @property
    def detalles(self) -> str | None:
        d = self._direccion_activa
        return d.detalles if d else None
