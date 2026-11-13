from datetime import UTC, datetime

from sqlalchemy import DateTime, Enum, ForeignKey, String
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base
from tdservice.app.models.enums import EstadoPasswordResetEnum
from tdservice.app.models.Usuario import Usuario


class PasswordReset(Base):
    """
    Modelo para gestionar solicitudes de reset de contraseña.

    Cada vez que un usuario solicita reset de contraseña, se crea un registro
    en esta tabla con el hash del código de 6 dígitos enviado por email y su
    fecha de expiración.

    El código se valida contra code_hash y el registro se marca como usado
    después.
    """
    
    __tablename__ = "password_resets"
    
    id: Mapped[int] = mapped_column(primary_key=True)
    usuario_id: Mapped[int] = mapped_column(ForeignKey("usuarios.id"), nullable=False)
    email: Mapped[str] = mapped_column(String(100), nullable=False)
    # Hash Argon2 del código de 6 dígitos (mismo algoritmo que las
    # contraseñas) -- antes se guardaba en texto plano y además embebido
    # sin cifrar dentro de un JWT, ver migración 109.
    code_hash: Mapped[str] = mapped_column(String(255), nullable=False)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    used_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    intentos_fallidos: Mapped[int] = mapped_column(default=0, server_default="0")
    estado: Mapped[EstadoPasswordResetEnum] = mapped_column(
        Enum(EstadoPasswordResetEnum, name="estado_password_reset_enum", create_type=False),
        default=EstadoPasswordResetEnum.ACTIVO,
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=lambda: datetime.now(UTC)
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=lambda: datetime.now(UTC),
        onupdate=lambda: datetime.now(UTC),
    )
    
    usuario: Mapped["Usuario"] = relationship("Usuario")
    
    def is_expired(self) -> bool:
        """Verifica si el token ha expirado usando instantes UTC consistentes."""
        exp = (
            self.expires_at
            if self.expires_at.tzinfo is not None
            else self.expires_at.replace(tzinfo=UTC)
        )
        return datetime.now(UTC) >= exp
    
    def is_used(self) -> bool:
        """Verifica si el token ya fue usado"""
        return self.used_at is not None
    
    def is_valid(self) -> bool:
        """Verifica si el token es válido (no expirado y no usado)"""
        return not self.is_expired() and not self.is_used() and self.estado == EstadoPasswordResetEnum.ACTIVO
