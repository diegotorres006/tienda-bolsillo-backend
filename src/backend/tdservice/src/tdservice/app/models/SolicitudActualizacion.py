from datetime import date, datetime
from typing import TYPE_CHECKING

from sqlalchemy import Boolean, Date, Enum, ForeignKey, String, Text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base
from tdservice.app.models.enums import (
    EstadoSolicitudActualizacionEnum,
    SexoEnum,
    TipoPersonaEnum,
)

if TYPE_CHECKING:
    from tdservice.app.models.Cliente import Cliente
    from tdservice.app.models.Cuenta import Cuenta
    from tdservice.app.models.Documento import Documento
    from tdservice.app.models.Proveedor import Proveedor
    from tdservice.app.models.Usuario import Usuario


class SolicitudActualizacionIdentidad(Base):
    __tablename__ = "solicitudes_actualizacion_identidad"

    id: Mapped[int] = mapped_column(primary_key=True)

    # Perfil propietario (solo uno activo a la vez)
    cliente_id: Mapped[int | None] = mapped_column(ForeignKey("clientes.id"), nullable=True)
    proveedor_id: Mapped[int | None] = mapped_column(ForeignKey("proveedores.id"), nullable=True)

    # Shadow fields: nuevos datos de identidad propuestos
    pre_tipo_identificacion: Mapped[str | None] = mapped_column(String(20), nullable=True)
    pre_numero_identificacion: Mapped[str | None] = mapped_column(String(20), nullable=True)
    # Para proveedores: el campo RUC también puede actualizarse
    pre_ruc: Mapped[str | None] = mapped_column(String(13), nullable=True)
    # Razón social propuesta (proveedor) -- nombre registrado ante el SRI,
    # distinto de nombre_comercial (que se pide en Nivel 0).
    pre_razon_social: Mapped[str | None] = mapped_column(String(255), nullable=True)
    # Nivel 1 de cliente: fecha de nacimiento propuesta (no existía como PRE_ hasta ahora)
    pre_fecha_nacimiento: Mapped[date | None] = mapped_column(Date, nullable=True)

    # Nivel 1 de cliente: nombre/apellido/género propuestos -- solo aplica
    # cuando pre_tipo_persona != J (para Jurídica el nombre a mostrar del
    # cliente se sincroniza desde pre_*_representante al aprobar).
    pre_primer_nombre: Mapped[str | None] = mapped_column(String(30), nullable=True)
    pre_segundo_nombre: Mapped[str | None] = mapped_column(String(30), nullable=True)
    pre_apellido_paterno: Mapped[str | None] = mapped_column(String(30), nullable=True)
    pre_apellido_materno: Mapped[str | None] = mapped_column(String(30), nullable=True)
    pre_sexo: Mapped[SexoEnum | None] = mapped_column(
        Enum(SexoEnum, name="sexo_enum", create_type=False), nullable=True
    )

    # Nivel 1 de cliente: tipo de persona propuesto (Natural/Jurídica/Extranjero,
    # ver TipoPersonaIdentidadEnum) -- antes del registro por niveles no había
    # forma de que un cliente cambiara su tipo_persona/es_extranjero desde N0.
    pre_tipo_persona: Mapped[TipoPersonaEnum | None] = mapped_column(
        Enum(TipoPersonaEnum, name="tipo_persona_enum", create_type=False), nullable=True
    )
    pre_es_extranjero: Mapped[bool | None] = mapped_column(Boolean, nullable=True)

    # Fecha de constitución propuesta -- solo aplica cuando pre_tipo_persona
    # == 'J'. Igual que fecha_nacimiento para persona natural, respaldada
    # por el mismo RUC/documento que el resto de los datos de Jurídica.
    pre_fecha_constitucion: Mapped[date | None] = mapped_column(Date, nullable=True)

    # Representante legal propuesto (solo cuando pre_tipo_persona == 'J')
    pre_tipo_identificacion_representante: Mapped[str | None] = mapped_column(String(20), nullable=True)
    pre_numero_identificacion_representante: Mapped[str | None] = mapped_column(String(20), nullable=True)
    pre_primer_nombre_representante: Mapped[str | None] = mapped_column(String(50), nullable=True)
    pre_segundo_nombre_representante: Mapped[str | None] = mapped_column(String(50), nullable=True)
    pre_apellido_paterno_representante: Mapped[str | None] = mapped_column(String(50), nullable=True)
    pre_apellido_materno_representante: Mapped[str | None] = mapped_column(String(50), nullable=True)
    pre_fecha_nacimiento_representante: Mapped[date | None] = mapped_column(Date, nullable=True)
    pre_sexo_representante: Mapped[str | None] = mapped_column(String(1), nullable=True)

    # Cuenta bancaria en verificación -- ver migración 099. En un alta
    # inicial de Nivel 1 convive en la misma fila con los pre_* de
    # identidad (un solo review aprueba ambas cosas juntas); al agregar
    # una cuenta después de Nivel 1, la solicitud trae solo este campo
    # (pre_* de identidad quedan NULL) y reutiliza el mismo inbox/
    # endpoints de aprobar-rechazar que ya existen para identidad.
    cuenta_id: Mapped[int | None] = mapped_column(ForeignKey("cuentas.id"), nullable=True)

    estado: Mapped[EstadoSolicitudActualizacionEnum] = mapped_column(
        Enum(EstadoSolicitudActualizacionEnum, name="estado_solicitud_actualizacion_enum", create_type=False),
        default=EstadoSolicitudActualizacionEnum.PENDIENTE,
        nullable=False,
    )
    es_registro_inicial: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    # True cuando la solicitud se aprobó sola (cliente que pasó los gates
    # automáticos existentes), sin admin de por medio -- distingue el camino
    # automático del manual para la cola de auditoría asíncrona de soporte.
    # revisado_por queda NULL en ese caso (nadie humano la revisó).
    auto_aprobado: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    motivo_rechazo: Mapped[str | None] = mapped_column(Text, nullable=True)

    revisado_por: Mapped[int | None] = mapped_column(ForeignKey("usuarios.id"), nullable=True)
    fecha_revision: Mapped[datetime | None] = mapped_column(nullable=True)

    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(default=datetime.now, onupdate=datetime.now)

    cliente: Mapped["Cliente | None"] = relationship(foreign_keys=[cliente_id])
    proveedor: Mapped["Proveedor | None"] = relationship(foreign_keys=[proveedor_id])
    revisor: Mapped["Usuario | None"] = relationship(foreign_keys=[revisado_por])
    cuenta: Mapped["Cuenta | None"] = relationship(foreign_keys=[cuenta_id])
    documentos: Mapped[list["Documento"]] = relationship(back_populates="solicitud_actualizacion")
