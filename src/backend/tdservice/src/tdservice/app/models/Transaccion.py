from datetime import datetime

from sqlalchemy import DECIMAL, Boolean, Enum, ForeignKey, Integer, String, Text, text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base
from tdservice.app.models.enums import (
    EstadoCustodiaEnum,
    EstadoTransaccionEnum,
    MetodoPagoEnum,
    MotivoAnulacionEnum,
)


class Transaccion(Base):

    __tablename__ = "transacciones"

    id: Mapped[int] = mapped_column(primary_key=True)
    orden_id: Mapped[int | None] = mapped_column(ForeignKey("ofertas.id"), unique=True, nullable=True)
    cliente_id: Mapped[int] = mapped_column(ForeignKey("clientes.id"))
    proveedor_id: Mapped[int] = mapped_column(ForeignKey("proveedores.id"))
    monto_total: Mapped[float] = mapped_column(DECIMAL(10, 4))
    comision_plataforma: Mapped[float | None] = mapped_column(DECIMAL(10, 4), nullable=True)
    url_foto_transferencia: Mapped[str | None] = mapped_column(String(500), nullable=True)
    metodo_pago: Mapped[MetodoPagoEnum] = mapped_column(
        Enum(MetodoPagoEnum, name="metodo_pago_enum", create_type=False),
        nullable=False,
    )
    fecha_pago: Mapped[datetime | None] = mapped_column(nullable=True)
    fecha_entrega: Mapped[datetime | None] = mapped_column(nullable=True)
    codigo_verificacion: Mapped[str | None] = mapped_column(String(500), nullable=True)
    # Cuántos comprobantes lleva subidos el cliente para este pedido, y hasta
    # cuándo tiene el proveedor para revisar el último.
    intentos_comprobante: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default=text("0")
    )
    fecha_limite_validacion: Mapped[datetime | None] = mapped_column(
        nullable=True
    )
    # El caso se trabó y necesita a alguien de la mesa de ayuda.
    requiere_soporte: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default=text("false")
    )
    # Por qué se anuló el comprobante y, si hace falta, el detalle del negocio.
    motivo_anulacion: Mapped[MotivoAnulacionEnum | None] = mapped_column(
        Enum(MotivoAnulacionEnum, name="motivo_anulacion_enum", create_type=False),
        nullable=True,
    )
    nota_anulacion: Mapped[str | None] = mapped_column(Text, nullable=True)
    estado_custodia: Mapped[EstadoCustodiaEnum] = mapped_column(
        Enum(EstadoCustodiaEnum, name="estado_custodia_enum", create_type=False),
        nullable=False,
        default=EstadoCustodiaEnum.SIN_CUSTODIA,
        server_default=text("'SIN_CUSTODIA'"),
    )
    fecha_liberacion_custodia: Mapped[datetime | None] = mapped_column(
        nullable=True
    )
    fecha_reembolso_custodia: Mapped[datetime | None] = mapped_column(
        nullable=True
    )
    estado: Mapped[EstadoTransaccionEnum] = mapped_column(
        Enum(EstadoTransaccionEnum, name="estado_transaccion_enum", create_type=False),
        default=EstadoTransaccionEnum.PENDIENTE,
    )
    created_at: Mapped[datetime | None] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime | None] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    imagen = relationship(
        "ImagenTransferencia", back_populates="transaccion", uselist=False
    )
    transferencias = relationship(
        "Transferencia", back_populates="transaccion"
    )
    entrega = relationship("Entrega", back_populates="transaccion", uselist=False)

    oferta = relationship("Oferta", foreign_keys=[orden_id], viewonly=True)

    @property
    def local(self):
        return self.oferta.local if self.oferta else None
