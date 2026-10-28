from datetime import datetime
from decimal import Decimal
from uuid import UUID

from sqlalchemy import (
    DECIMAL,
    Boolean,
    DateTime,
    Enum,
    ForeignKey,
    Integer,
    Numeric,
    String,
    Text,
    text,
)
from sqlalchemy.dialects.postgresql import UUID as PG_UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base
from tdservice.app.models.enums import EstadoOfertaEnum, TipoEntregaOfertaEnum


class Oferta(Base):
    __tablename__ = "ofertas"

    id: Mapped[int] = mapped_column(primary_key=True)
    solicitud_id: Mapped[int] = mapped_column(
        ForeignKey("solicitudes.id"), nullable=False
    )
    proveedor_id: Mapped[int] = mapped_column(
        ForeignKey("proveedores.id"), nullable=False
    )
    local_id: Mapped[int] = mapped_column(
        ForeignKey("locales_proveedor.id"), nullable=False
    )
    descripcion: Mapped[str] = mapped_column(Text, nullable=False)
    total: Mapped[Decimal] = mapped_column(DECIMAL(10, 4), nullable=False)
    ofrece_retiro_tienda: Mapped[bool] = mapped_column(default=False, nullable=False)
    ofrece_envio_domicilio: Mapped[bool] = mapped_column(
        default=False, nullable=False
    )
    acepta_pago_local: Mapped[bool] = mapped_column(
        default=False, server_default=text("false"), nullable=False
    )
    acepta_transferencia: Mapped[bool] = mapped_column(
        default=True, server_default=text("true"), nullable=False
    )
    tiempo_retiro_tienda_minutos: Mapped[int] = mapped_column(Integer, default=0)
    tiempo_envio_domicilio_minutos: Mapped[int | None] = mapped_column(
        Integer, nullable=True
    )
    costo_envio_domicilio: Mapped[Decimal | None] = mapped_column(
        DECIMAL(10, 4), nullable=True
    )
    foto_url: Mapped[str | None] = mapped_column(String(500))
    imagen_id: Mapped[UUID | None] = mapped_column(
        PG_UUID(as_uuid=True),
        ForeignKey("imagenes_oferta.id"),
        nullable=True
    )
    fecha_aceptacion: Mapped[datetime | None] = mapped_column(DateTime)
    tipo_entrega_seleccionado: Mapped[TipoEntregaOfertaEnum | None] = mapped_column(
        Enum(TipoEntregaOfertaEnum, name="tipo_entrega_oferta_enum"),
        nullable=True,
    )
    recargo_entrega_seleccionado: Mapped[Decimal | None] = mapped_column(
        DECIMAL(10, 4), nullable=True
    )
    tiempo_entrega_seleccionado_minutos: Mapped[int | None] = mapped_column(
        Integer, nullable=True
    )
    total_final: Mapped[Decimal | None] = mapped_column(DECIMAL(10, 4), nullable=True)
    distancia_conduccion_km: Mapped[float | None] = mapped_column(
        Numeric(8, 3), nullable=True
    )
    modo_calculo_distancia: Mapped[str | None] = mapped_column(
        String(20), nullable=True  # 'google_driving' | 'haversine'
    )
    estado: Mapped[EstadoOfertaEnum] = mapped_column(
        Enum(EstadoOfertaEnum, name="estado_oferta_enum", create_type=False),
        default=EstadoOfertaEnum.ACTIVO,
    )
    # Hasta cuándo el cliente puede pagar esta reserva. Se guarda la fecha, no
    # el plazo: cambiar el parámetro no debe mover el reloj de las reservas ya
    # en curso.
    fecha_vencimiento_reserva: Mapped[datetime | None] = mapped_column(
        DateTime, nullable=True
    )
    # Evita que el job, que corre cada minuto, reenvíe el mismo aviso en cada
    # pasada. Se limpia cada vez que el reloj se fija o se reinicia.
    recordatorio_pago_enviado: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default=text("false")
    )
    # Reloj del proveedor: hasta cuándo tiene para confirmar que puede
    # atender el pedido. Corre antes que el de pago, no en paralelo.
    fecha_vencimiento_confirmacion: Mapped[datetime | None] = mapped_column(
        DateTime, nullable=True
    )
    # Evidencia alternativa a la foto: descripción libre de lo que se
    # ofrece (negocios sin proforma) o respaldo de la proforma adjunta
    # (negocios con proforma). El precio vinculante sigue siendo `total`.
    descripcion_evidencia: Mapped[str | None] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    solicitud: Mapped["Solicitud"] = relationship(back_populates="ofertas")
    proveedor: Mapped["Proveedor"] = relationship(back_populates="ofertas")
    local: Mapped["LocalProveedor"] = relationship(back_populates="ofertas")
    detalles: Mapped[list["DetalleOferta"]] = relationship(
        back_populates="oferta", cascade="all, delete-orphan"
    )
    # Portada: ver el comentario equivalente en Solicitud.imagen.
    imagen: Mapped["ImagenOferta | None"] = relationship(
        foreign_keys=[imagen_id], uselist=False, post_update=True
    )
    imagenes: Mapped[list["ImagenOferta"]] = relationship(
        back_populates="oferta",
        foreign_keys="ImagenOferta.oferta_id",
        order_by="ImagenOferta.orden",
        cascade="all, delete-orphan",
    )
    proforma: Mapped["ProformaOferta | None"] = relationship(
        back_populates="oferta",
        foreign_keys="ProformaOferta.oferta_id",
        uselist=False,
        cascade="all, delete-orphan",
    )


class DetalleOferta(Base):
    __tablename__ = "detalles_oferta"

    id: Mapped[int] = mapped_column(primary_key=True)
    oferta_id: Mapped[int] = mapped_column(
        ForeignKey("ofertas.id"), nullable=False
    )
    nombre_producto: Mapped[str | None] = mapped_column(String(100))
    descripcion_producto: Mapped[str | None] = mapped_column(Text)
    precio_unitario: Mapped[Decimal | None] = mapped_column(DECIMAL(10, 4))
    cantidad: Mapped[int | None] = mapped_column(Integer)
    subtotal_linea: Mapped[Decimal | None] = mapped_column(DECIMAL(10, 4))

    oferta: Mapped["Oferta"] = relationship(back_populates="detalles")
