from datetime import datetime
from typing import TYPE_CHECKING

from sqlalchemy import (
    Boolean,
    Enum,
    ForeignKey,
    LargeBinary,
    SmallInteger,
    String,
    Text,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base
from tdservice.app.models.enums import EstadoDocumentoEnum, TipoDocumentoEnum

if TYPE_CHECKING:
    from tdservice.app.models.Cliente import Cliente
    from tdservice.app.models.Cuenta import Cuenta
    from tdservice.app.models.Proveedor import Proveedor
    from tdservice.app.models.SolicitudActualizacion import (
        SolicitudActualizacionIdentidad,
    )
    from tdservice.app.models.Usuario import Usuario


class Documento(Base):
    __tablename__ = "documentos"

    id: Mapped[int] = mapped_column(primary_key=True)
    proveedor_id: Mapped[int | None] = mapped_column(ForeignKey("proveedores.id"))
    cliente_id: Mapped[int | None] = mapped_column(ForeignKey("clientes.id"))
    # Certificado bancario que respalda una Cuenta
    # específica -- ver migración 099.
    cuenta_id: Mapped[int | None] = mapped_column(ForeignKey("cuentas.id"))
    partner_id: Mapped[int | None] = mapped_column()  # FK a partners (no mapeado)
    # Vincula el documento a una solicitud de actualización pendiente de aprobación
    solicitud_actualizacion_id: Mapped[int | None] = mapped_column(
        ForeignKey("solicitudes_actualizacion_identidad.id"), nullable=True
    )
    tipo_documento: Mapped[TipoDocumentoEnum] = mapped_column(
        Enum(TipoDocumentoEnum, name="tipo_documento_enum", create_type=False),
        nullable=False
    )
    nombre_archivo: Mapped[str] = mapped_column(String(100), nullable=False)
    ruta_archivo: Mapped[str | None] = mapped_column(String(500), nullable=True)
    contenido_pdf: Mapped[bytes | None] = mapped_column(LargeBinary, nullable=True)
    # MIME type del archivo: 'application/pdf', 'image/jpeg', 'image/png', etc.
    mime_type: Mapped[str] = mapped_column(String(100), default='application/pdf', nullable=False)
    # Orden dentro del tipo de documento (1=principal/delantera, 2=trasera, etc.)
    orden: Mapped[int] = mapped_column(SmallInteger, default=1, nullable=False)
    observaciones: Mapped[str | None] = mapped_column(Text)
    verificado: Mapped[bool] = mapped_column(Boolean, default=False)
    verificado_por: Mapped[int | None] = mapped_column(ForeignKey("usuarios.id"))
    fecha_verificacion: Mapped[datetime | None] = mapped_column()
    estado: Mapped[EstadoDocumentoEnum] = mapped_column(
        Enum(EstadoDocumentoEnum, name="estado_documento_enum", create_type=False),
        default=EstadoDocumentoEnum.PENDIENTE
    )
    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    proveedor: Mapped["Proveedor | None"] = relationship(back_populates="documentos")
    cliente: Mapped["Cliente | None"] = relationship(back_populates="documentos")
    cuenta: Mapped["Cuenta | None"] = relationship(back_populates="documentos")
    verificador: Mapped["Usuario | None"] = relationship()
    solicitud_actualizacion: Mapped["SolicitudActualizacionIdentidad | None"] = relationship(
        back_populates="documentos"
    )
