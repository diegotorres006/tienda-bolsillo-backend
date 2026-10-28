from datetime import datetime
from typing import TYPE_CHECKING

from sqlalchemy import Boolean, Enum, ForeignKey, String
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base
from tdservice.app.models.enums import EstadoUsuarioEnum, RolUsuarioEnum

if TYPE_CHECKING:
    from tdservice.app.models.Calificacion import Calificacion
    from tdservice.app.models.CalificacionApp import CalificacionApp
    from tdservice.app.models.Cliente import Cliente
    from tdservice.app.models.DispositivoUsuario import DispositivoUsuario
    from tdservice.app.models.Proveedor import LocalProveedor, Proveedor


class Usuario(Base):
    __tablename__ = "usuarios"

    id: Mapped[int] = mapped_column(primary_key=True)
    email: Mapped[str] = mapped_column(String(100), unique=True, nullable=False)
    password_hash: Mapped[str] = mapped_column(String(255), nullable=False)
    numero_dactilar: Mapped[str | None] = mapped_column(String(50), unique=True)
    cuenta_concurrente: Mapped[bool] = mapped_column(Boolean, default=False)
    # Tope de dispositivos con sesión viva a la vez cuando cuenta_concurrente
    # es True (ver refresh_token_repository.enforce_device_cap). Por cuenta,
    # no global, para poder venderlo como upgrade a cliente o proveedor sin
    # tocar código -- hoy se sube a mano (no hay endpoint de soporte para
    # esto todavía, ver migración 107).
    max_dispositivos_concurrentes: Mapped[int] = mapped_column(default=3, nullable=False)
    acepta_terminos: Mapped[bool] = mapped_column(Boolean, default=False)
    acepta_uso_datos: Mapped[bool] = mapped_column(Boolean, default=False)
    fecha_aceptacion_terminos: Mapped[datetime | None] = mapped_column()
    fecha_aceptacion_datos: Mapped[datetime | None] = mapped_column()
    ultimo_acceso: Mapped[datetime | None] = mapped_column()
    bloqueado_hasta: Mapped[datetime | None] = mapped_column()
    fecha_suspension: Mapped[datetime | None] = mapped_column()
    estado: Mapped[EstadoUsuarioEnum] = mapped_column(
        Enum(EstadoUsuarioEnum, name="estado_usuario_enum", create_type=False),
        default=EstadoUsuarioEnum.PENDIENTE,
    )
    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )
    fcm_token: Mapped[str | None] = mapped_column(String(512), unique=True)
    current_platform: Mapped[str | None] = mapped_column(String(32), unique=False)
    email_verification_code: Mapped[str | None] = mapped_column(String(6))
    code_expires_at: Mapped[datetime | None] = mapped_column()
    email_verified: Mapped[bool] = mapped_column(Boolean, default=False)
    intentos_verificacion_email: Mapped[int] = mapped_column(default=0, server_default="0")
    recordatorios_cliente_activos: Mapped[bool] = mapped_column(
        Boolean, default=True, nullable=False
    )
    recordatorios_proveedor_activos: Mapped[bool] = mapped_column(
        Boolean, default=True, nullable=False
    )
    # Cuenta delegada de sucursal (Fase 2 / HU-2a): un Usuario "miembro" opera
    # un único LocalProveedor ajeno, en vez de ser dueño de un Proveedor
    # propio. Nunca coexiste con `proveedor` no-nulo — se crea recién al
    # activar una InvitacionLocal, nunca por autoregistro.
    local_operado_id: Mapped[int | None] = mapped_column(
        ForeignKey("locales_proveedor.id"), nullable=True
    )

    roles: Mapped[list["UsuarioRol"]] = relationship(back_populates="usuario")
    cliente: Mapped["Cliente | None"] = relationship(back_populates="usuario")
    proveedor: Mapped["Proveedor | None"] = relationship(
        back_populates="usuario", foreign_keys="Proveedor.usuario_id"
    )
    local_operado: Mapped["LocalProveedor | None"] = relationship(
        back_populates="miembro", foreign_keys=[local_operado_id]
    )
    calificaciones_emitidas: Mapped[list["Calificacion"]] = relationship(
        foreign_keys="Calificacion.evaluador_id",
        back_populates="evaluador",
    )
    calificaciones_recibidas: Mapped[list["Calificacion"]] = relationship(
        foreign_keys="Calificacion.evaluado_id",
        back_populates="evaluado",
    )
    calificaciones_app: Mapped[list["CalificacionApp"]] = relationship(
        back_populates="usuario"
    )
    dispositivos: Mapped[list["DispositivoUsuario"]] = relationship(
        back_populates="usuario",
        cascade="all, delete-orphan",
        order_by="DispositivoUsuario.created_at",
    )
    cuentas_dispositivo: Mapped[list["CuentaDispositivo"]] = relationship(
        back_populates="usuario",
        cascade="all, delete-orphan",
        order_by="CuentaDispositivo.created_at",
    )

    @property
    def proveedor_operado(self) -> "Proveedor | None":
        """La red de Proveedor sobre la que este Usuario puede operar, sea
        dueño (`proveedor`) o miembro delegado de una sucursal."""
        if self.proveedor is not None:
            return self.proveedor
        if self.local_operado is not None:
            return self.local_operado.proveedor
        return None

    @property
    def local_id_operado(self) -> int | None:
        """El local concreto desde el que este Usuario opera. Para un
        miembro delegado es su propio local; para el dueño, preserva el
        comportamiento previo de usar el primer local del proveedor."""
        if self.local_operado_id is not None:
            return self.local_operado_id
        proveedor = self.proveedor
        if proveedor is not None and proveedor.locales:
            return proveedor.locales[0].id
        return None


class UsuarioRol(Base):
    __tablename__ = "usuarios_roles"

    id: Mapped[int] = mapped_column(primary_key=True)
    usuario_id: Mapped[int] = mapped_column(ForeignKey("usuarios.id"), nullable=False)
    rol: Mapped[RolUsuarioEnum] = mapped_column(
        Enum(RolUsuarioEnum, name="rol_usuario_enum", create_type=False),
        nullable=False,
    )
    activo: Mapped[bool] = mapped_column(Boolean, default=True)
    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    usuario: Mapped["Usuario"] = relationship(back_populates="roles")
