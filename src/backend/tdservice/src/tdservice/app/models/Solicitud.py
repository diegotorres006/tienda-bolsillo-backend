from datetime import datetime
from decimal import Decimal
from typing import TYPE_CHECKING
from uuid import UUID

from sqlalchemy import DECIMAL, DateTime, Enum, ForeignKey, Integer, String, Text, text
from sqlalchemy.dialects.postgresql import UUID as PG_UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base
from tdservice.app.models.enums import EstadoSolicitudEnum, TipoSolicitudEnum

if TYPE_CHECKING:
    from tdservice.app.models.Categoria import Categoria
    from tdservice.app.models.Cliente import Cliente
    from tdservice.app.models.ClienteDireccion import ClienteDireccion
    from tdservice.app.models.Direccion import Canton
    from tdservice.app.models.ImagenSolicitud import ImagenSolicitud
    from tdservice.app.models.Oferta import Oferta
    from tdservice.app.models.Proveedor import LocalProveedor

# HU-5: única fuente de verdad del radio por defecto -- antes coincidía por
# casualidad en 3 lugares (esta columna, el fallback de create_solicitud y
# el de ampliar_radio_sin_ofertas), sin nada que obligara a los tres a
# seguir de acuerdo si alguno cambiaba.
RADIO_BUSQUEDA_DEFECTO_KM = Decimal("5.00")


class Solicitud(Base):
    __tablename__ = "solicitudes"

    id: Mapped[int] = mapped_column(primary_key=True)
    cliente_id: Mapped[int] = mapped_column(
        ForeignKey("clientes.id"), nullable=False
    )
    titulo: Mapped[str] = mapped_column(String(150), nullable=False, default="")
    descripcion: Mapped[str] = mapped_column(Text, nullable=False)
    tipo_solicitud: Mapped[TipoSolicitudEnum] = mapped_column(
        Enum(TipoSolicitudEnum, name="tipo_solicitud_enum", create_type=False),
        default=TipoSolicitudEnum.PRODUCTO,
    )
    imagen_id: Mapped[UUID | None] = mapped_column(
        PG_UUID(as_uuid=True), ForeignKey("imagenes_solicitudes.id"), nullable=True
    )
    # Procedencia, no fuente de verdad: la libreta precarga el formulario,
    # pero lo que vale para este pedido es el snapshot de abajo. Así,
    # editar una dirección guardada no reubica pedidos ya publicados.
    cliente_direccion_id: Mapped[int | None] = mapped_column(
        ForeignKey("clientes_direcciones.id"), nullable=True
    )
    latitud: Mapped[Decimal] = mapped_column(DECIMAL(10, 8), nullable=False)
    longitud: Mapped[Decimal] = mapped_column(DECIMAL(11, 8), nullable=False)
    referencia_entrega: Mapped[str | None] = mapped_column(Text, nullable=True)
    calle_principal: Mapped[str | None] = mapped_column(String(150), nullable=True)
    calle_secundaria: Mapped[str | None] = mapped_column(String(150), nullable=True)
    numero_casa: Mapped[str | None] = mapped_column(String(20), nullable=True)
    canton_id: Mapped[int | None] = mapped_column(
        ForeignKey("cantones.id"), nullable=True
    )
    radio_busqueda_km: Mapped[Decimal] = mapped_column(
        DECIMAL(5, 2), default=RADIO_BUSQUEDA_DEFECTO_KM
    )
    # Con qué radio se publicó. No se puede deducir de la columna de arriba:
    # el descubrimiento la lleva al tope en 25 minutos, así que para cuando el
    # pedido expira ya no dice nada del punto de partida. NULL = no consta
    # (pedidos anteriores a la migración 082).
    radio_busqueda_inicial_km: Mapped[Decimal | None] = mapped_column(
        DECIMAL(5, 2), nullable=True
    )
    # Cuántas veces el sistema ya amplió este radio buscando ofertas. Ampliar
    # sin techo terminaría ofreciendo el pedido a negocios demasiado lejos
    # como para atenderlo.
    radio_ampliado_veces: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default=text("0")
    )
    fecha_expiracion: Mapped[datetime | None] = mapped_column(DateTime)
    fecha_cierre: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    categoria_id: Mapped[int | None] = mapped_column(
        ForeignKey("categorias.id"), nullable=True
    )
    categoria_otro: Mapped[str | None] = mapped_column(String(100), nullable=True)
    estado: Mapped[EstadoSolicitudEnum] = mapped_column(
        Enum(EstadoSolicitudEnum, name="estado_solicitud_enum", create_type=False),
        default=EstadoSolicitudEnum.ACTIVO,
    )
    # Brecha 5 (HU-2a): soft lock para que dos locales de la misma red no
    # oferten el mismo pedido a la vez. TTL corto, no un lock de fila -- el
    # reclamo expira solo si el operador abandona el formulario.
    reclamada_por_local_id: Mapped[int | None] = mapped_column(
        ForeignKey("locales_proveedor.id"), nullable=True
    )
    reclamada_expira_en: Mapped[datetime | None] = mapped_column(
        DateTime, nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    cliente: Mapped["Cliente"] = relationship(back_populates="solicitudes")
    ofertas: Mapped[list["Oferta"]] = relationship(back_populates="solicitud")
    # Portada: desnormalizada a propósito para que el listado del proveedor
    # pinte una foto por pedido sin un join. post_update rompe el ciclo entre
    # esta FK y imagenes_solicitudes.solicitud_id al hacer flush.
    imagen: Mapped["ImagenSolicitud | None"] = relationship(
        foreign_keys=[imagen_id], uselist=False, post_update=True
    )
    imagenes: Mapped[list["ImagenSolicitud"]] = relationship(
        back_populates="solicitud",
        foreign_keys="ImagenSolicitud.solicitud_id",
        order_by="ImagenSolicitud.orden",
        cascade="all, delete-orphan",
    )
    cliente_direccion: Mapped["ClienteDireccion | None"] = relationship(
        back_populates="solicitudes"
    )
    canton: Mapped["Canton | None"] = relationship()
    categorias: Mapped[list["Categoria"]] = relationship(
        "Categoria",
        secondary="solicitud_categoria",
        back_populates="solicitudes",
    )
    reclamada_por: Mapped["LocalProveedor | None"] = relationship(
        foreign_keys=[reclamada_por_local_id]
    )

