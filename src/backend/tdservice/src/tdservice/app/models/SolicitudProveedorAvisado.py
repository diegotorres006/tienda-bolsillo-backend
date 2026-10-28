from datetime import datetime

from sqlalchemy import DateTime, ForeignKey, Integer, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column

from tdservice.app.core.database import Base


class SolicitudProveedorAvisado(Base):
    """Un renglón por cada push NEW_REQUEST que salió.

    La ampliación de radio decidía a quién avisar restando conjuntos
    geográficos, y eso deja afuera para siempre a quien estaba dentro del
    radio viejo con la recepción apagada: nunca recibió el aviso, pero la
    geometría lo cuenta como alcanzado. Con el envío registrado la pregunta
    pasa a ser la correcta -- a quién no le sonó todavía este pedido.
    """

    __tablename__ = "solicitudes_proveedores_avisados"
    __table_args__ = (
        UniqueConstraint(
            "solicitud_id", "usuario_id", name="uq_solicitud_proveedor_avisado"
        ),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    solicitud_id: Mapped[int] = mapped_column(
        ForeignKey("solicitudes.id", ondelete="CASCADE"), nullable=False
    )
    # El destinatario del push es el usuario, no el proveedor: es la clave con
    # la que trabajan usuarios_proveedores_en_radio y el envío.
    usuario_id: Mapped[int] = mapped_column(
        ForeignKey("usuarios.id", ondelete="CASCADE"), nullable=False
    )
    created_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.now)
