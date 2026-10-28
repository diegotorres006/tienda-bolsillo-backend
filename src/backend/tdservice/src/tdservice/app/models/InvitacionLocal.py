from datetime import datetime
from typing import TYPE_CHECKING

from sqlalchemy import DateTime, ForeignKey, Integer, String, text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base

if TYPE_CHECKING:
    from tdservice.app.models.Proveedor import LocalProveedor
    from tdservice.app.models.Usuario import Usuario


class InvitacionLocal(Base):
    """Invitación pendiente para que un local opere con su propia cuenta.

    El Usuario delegado recién se crea al activar la invitación (no antes),
    para no dejar filas de Usuario con password_hash inservible si nunca se
    acepta. `local_id` es unique: un local admite una sola invitación viva a
    la vez, reenviar reemplaza la anterior en vez de acumular tokens válidos.
    """

    __tablename__ = "invitaciones_local"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    local_id: Mapped[int] = mapped_column(
        ForeignKey("locales_proveedor.id", ondelete="CASCADE"),
        nullable=False,
        unique=True,
    )
    email: Mapped[str] = mapped_column(String(100), nullable=False)
    token: Mapped[str] = mapped_column(String(64), nullable=False, unique=True)
    invitado_por_usuario_id: Mapped[int] = mapped_column(
        ForeignKey("usuarios.id"), nullable=False
    )
    expires_at: Mapped[datetime] = mapped_column(DateTime, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime, server_default=text("now()")
    )

    local: Mapped["LocalProveedor"] = relationship(foreign_keys=[local_id])
    invitado_por: Mapped["Usuario"] = relationship(
        foreign_keys=[invitado_por_usuario_id]
    )

    def is_expired(self) -> bool:
        return datetime.now() > self.expires_at
