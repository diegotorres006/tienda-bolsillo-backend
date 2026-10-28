from datetime import datetime
from typing import TYPE_CHECKING

from sqlalchemy import Boolean, DateTime, Enum, ForeignKey, Integer, text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base
from tdservice.app.models.enums import EstadoTraspasoEnum

if TYPE_CHECKING:
    from tdservice.app.models.Oferta import Oferta
    from tdservice.app.models.Proveedor import LocalProveedor
    from tdservice.app.models.Solicitud import Solicitud
    from tdservice.app.models.Usuario import Usuario


class TraspasoSolicitud(Base):
    """Traslado de una Solicitud entre locales de la misma red de proveedor
    (Fase 4 / HU-2c) -- nunca "avisar y ya": es una propuesta con ventana de
    tiempo (`expira_en`) que el destino debe confirmar (`ack`) para que la
    Solicitud pase a su bandeja normal. Si nadie confirma, el job de
    escalamiento la mueve sola al siguiente eslabón de la cadena del
    proveedor, hasta un destino final garantizado (`SIN_ATENDER`).

    Requiere `Enum(..., name=..., create_type=False)` explícito -- sin esto,
    un commit con 2+ filas de este modelo revienta (ver memoria del split de
    EstadoEnum)."""

    __tablename__ = "traspasos_solicitud"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    solicitud_id: Mapped[int] = mapped_column(
        ForeignKey("solicitudes.id", ondelete="CASCADE"), nullable=False
    )
    # NULL = traspaso de la Solicitud antes de ofertar (el caso original).
    # Con valor, es el traspaso de una Oferta ya activa -- el ack reasigna
    # `Oferta.local_id` al destino en vez de solo abrirle la bandeja.
    oferta_id: Mapped[int | None] = mapped_column(
        ForeignKey("ofertas.id", ondelete="CASCADE"), nullable=True
    )
    # Misma red en origen y destino siempre -- un traspaso nunca cruza de un
    # Proveedor a otro, solo entre sus propios locales.
    proveedor_id: Mapped[int] = mapped_column(
        ForeignKey("proveedores.id", ondelete="CASCADE"), nullable=False
    )
    origen_local_id: Mapped[int] = mapped_column(
        ForeignKey("locales_proveedor.id"), nullable=False
    )
    destino_local_id: Mapped[int] = mapped_column(
        ForeignKey("locales_proveedor.id"), nullable=False
    )
    estado: Mapped[EstadoTraspasoEnum] = mapped_column(
        Enum(EstadoTraspasoEnum, name="estado_traspaso_enum", create_type=False),
        default=EstadoTraspasoEnum.PROPUESTO,
        nullable=False,
    )
    # True cuando lo creó el job de escalamiento (destino no respondió a
    # tiempo), False cuando lo eligió un operador a mano.
    es_automatico: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default=text("false")
    )
    creado_por_usuario_id: Mapped[int | None] = mapped_column(
        ForeignKey("usuarios.id"), nullable=True
    )
    expira_en: Mapped[datetime] = mapped_column(DateTime, nullable=False)
    resuelto_en: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime, server_default=text("now()")
    )

    solicitud: Mapped["Solicitud"] = relationship(foreign_keys=[solicitud_id])
    oferta: Mapped["Oferta | None"] = relationship(foreign_keys=[oferta_id])
    origen_local: Mapped["LocalProveedor"] = relationship(
        foreign_keys=[origen_local_id]
    )
    destino_local: Mapped["LocalProveedor"] = relationship(
        foreign_keys=[destino_local_id]
    )
    creado_por: Mapped["Usuario | None"] = relationship(
        foreign_keys=[creado_por_usuario_id]
    )
