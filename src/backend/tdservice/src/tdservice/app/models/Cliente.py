from datetime import date, datetime
from uuid import UUID

from sqlalchemy import Boolean, Date, Enum, ForeignKey, Integer, String
from sqlalchemy.dialects.postgresql import UUID as PG_UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base
from tdservice.app.models.enums import (
    EstadoClienteEnum,
    NivelRegistroClienteEnum,
    SexoEnum,
    TipoPersonaEnum,
    TiposIdentificacionEnum,
)


class Cliente(Base):
    __tablename__ = "clientes"

    id: Mapped[int] = mapped_column(primary_key=True)
    usuario_id: Mapped[int] = mapped_column(
        ForeignKey("usuarios.id"), unique=True, nullable=False
    )
    tipo_persona: Mapped[TipoPersonaEnum] = mapped_column(
        Enum(TipoPersonaEnum, name="tipo_persona_enum", create_type=False),
        nullable=False,
    )
    es_extranjero: Mapped[bool] = mapped_column(Boolean, default=False)
    tipo_identificacion: Mapped[TiposIdentificacionEnum | None] = mapped_column(
        Enum(TiposIdentificacionEnum, name="tipos_identificacion_enum", create_type=False),
        nullable=True,
    )
    numero_identificacion: Mapped[str | None] = mapped_column(
        String(20), unique=True, nullable=True
    )
    codigo_cliente: Mapped[str] = mapped_column(String(20), unique=True, nullable=False)
    primer_nombre: Mapped[str | None] = mapped_column(String(30))
    segundo_nombre: Mapped[str | None] = mapped_column(String(30))
    apellido_paterno: Mapped[str | None] = mapped_column(String(30))
    apellido_materno: Mapped[str | None] = mapped_column(String(30))
    fecha_nacimiento: Mapped[date | None] = mapped_column(Date)
    fecha_constitucion: Mapped[date | None] = mapped_column(Date)
    sexo: Mapped[SexoEnum | None] = mapped_column(
        Enum(SexoEnum, name="sexo_enum", create_type=False)
    )
    edad: Mapped[int | None] = mapped_column(Integer)

    # Representante legal (solo para tipo_persona == 'J')
    tipo_identificacion_representante: Mapped[str | None] = mapped_column(String(20))
    numero_identificacion_representante: Mapped[str | None] = mapped_column(String(20))
    primer_nombre_representante: Mapped[str | None] = mapped_column(String(50))
    segundo_nombre_representante: Mapped[str | None] = mapped_column(String(50))
    apellido_paterno_representante: Mapped[str | None] = mapped_column(String(50))
    apellido_materno_representante: Mapped[str | None] = mapped_column(String(50))
    fecha_nacimiento_representante: Mapped[date | None] = mapped_column(Date)
    sexo_representante: Mapped[str | None] = mapped_column(String(1))

    estado: Mapped[EstadoClienteEnum] = mapped_column(
        Enum(EstadoClienteEnum, name="estado_cliente_enum", create_type=False),
        default=EstadoClienteEnum.ACTIVO,
    )
    nivel_registro: Mapped[NivelRegistroClienteEnum] = mapped_column(
        Enum(NivelRegistroClienteEnum, name="nivel_registro_cliente_enum", create_type=False),
        default=NivelRegistroClienteEnum.N0,
        nullable=False,
    )
    foto_perfil_id: Mapped[UUID | None] = mapped_column(
        PG_UUID(as_uuid=True), ForeignKey("imagenes.id"), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    usuario: Mapped["Usuario"] = relationship(back_populates="cliente")
    telefonos: Mapped[list["Telefono"]] = relationship(back_populates="cliente")
    direcciones: Mapped[list["Direccion"]] = relationship(back_populates="cliente")
    clientes_direcciones: Mapped[list["ClienteDireccion"]] = relationship(
        back_populates="cliente"
    )
    solicitudes: Mapped[list["Solicitud"]] = relationship(back_populates="cliente")
    foto_perfil: Mapped["Imagen | None"] = relationship("Imagen", foreign_keys=[foto_perfil_id])
    documentos: Mapped[list["Documento"]] = relationship(back_populates="cliente")
