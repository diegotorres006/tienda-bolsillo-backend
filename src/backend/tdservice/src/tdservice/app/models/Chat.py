"""
Modelos ORM para el sistema de chat.

Tablas: conversaciones, mensajes
Reglas de negocio modeladas:
  - Una conversación por (oferta_id, cliente_id, proveedor_id).
  - iniciada_por_cliente se activa cuando el cliente envía el primer mensaje.
  - estado: ACTIVA | BLOQUEADA
  - mensajes: TEXT e IMAGE; la imagen se guarda en binario y se pide aparte.
"""

from datetime import datetime
from typing import TYPE_CHECKING

from sqlalchemy import (
    BigInteger,
    Boolean,
    CheckConstraint,
    DateTime,
    ForeignKey,
    Integer,
    LargeBinary,
    String,
    Text,
    UniqueConstraint,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base

if TYPE_CHECKING:
    from tdservice.app.models.Cliente import Cliente
    from tdservice.app.models.Oferta import Oferta
    from tdservice.app.models.Proveedor import Proveedor


class Conversacion(Base):
    __tablename__ = "conversaciones"

    __table_args__ = (
        UniqueConstraint("oferta_id", "cliente_id", "proveedor_id",
                         name="uq_conversacion_oferta"),
        CheckConstraint("estado IN ('ACTIVA', 'BLOQUEADA')",
                        name="chk_conversacion_estado"),
    )

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    oferta_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("ofertas.id", ondelete="CASCADE"), nullable=False, index=True
    )
    cliente_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("clientes.id", ondelete="CASCADE"), nullable=False, index=True
    )
    proveedor_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("proveedores.id", ondelete="CASCADE"), nullable=False, index=True
    )
    estado: Mapped[str] = mapped_column(String(20), nullable=False, default="ACTIVA", index=True)
    # Se pone en True cuando el cliente envía el primer mensaje
    iniciada_por_cliente: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now(), onupdate=func.now()
    )

    oferta: Mapped["Oferta"] = relationship("Oferta", lazy="joined")
    cliente: Mapped["Cliente"] = relationship("Cliente", lazy="joined",
                                               foreign_keys=[cliente_id])
    proveedor: Mapped["Proveedor"] = relationship("Proveedor", lazy="joined",
                                                   foreign_keys=[proveedor_id])
    mensajes: Mapped[list["Mensaje"]] = relationship(
        "Mensaje",
        back_populates="conversacion",
        cascade="all, delete-orphan",
        order_by="Mensaje.enviado_at.asc()",
    )

    @property
    def esta_activa(self) -> bool:
        return self.estado == "ACTIVA"

    @property
    def esta_bloqueada(self) -> bool:
        return self.estado == "BLOQUEADA"


class Mensaje(Base):
    __tablename__ = "mensajes"

    __table_args__ = (
        CheckConstraint("remitente_tipo IN ('CLIENTE', 'PROVEEDOR')",
                        name="chk_mensaje_remitente_tipo"),
        CheckConstraint("tipo_contenido IN ('TEXT', 'IMAGE', 'CALL', 'EVENT')",
                        name="chk_mensaje_tipo_contenido"),
        CheckConstraint("contenido IS NOT NULL OR imagen IS NOT NULL",
                        name="chk_mensaje_tiene_contenido"),
    )

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    conversacion_id: Mapped[int] = mapped_column(
        BigInteger, ForeignKey("conversaciones.id", ondelete="CASCADE"),
        nullable=False, index=True
    )
    remitente_tipo: Mapped[str] = mapped_column(String(10), nullable=False)
    remitente_id: Mapped[int] = mapped_column(Integer, nullable=False)
    contenido: Mapped[str | None] = mapped_column(Text, nullable=True)
    # TEXT ahora, IMAGE en el futuro
    tipo_contenido: Mapped[str] = mapped_column(String(10), nullable=False, default="TEXT")
    # Los bytes se sirven en GET /chat/mensajes/{id}/imagen, no dentro del
    # mensaje: el historial de una conversación devolvía cada foto completa,
    # así que abrir un chat con veinte bajaba las veinte.
    imagen: Mapped[bytes | None] = mapped_column(LargeBinary, nullable=True)
    imagen_mime: Mapped[str | None] = mapped_column(String(30), nullable=True)
    enviado_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )
    leido_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )

    conversacion: Mapped["Conversacion"] = relationship(
        "Conversacion", back_populates="mensajes"
    )
