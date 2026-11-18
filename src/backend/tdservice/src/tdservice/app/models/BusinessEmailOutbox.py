from datetime import UTC, datetime
from sqlalchemy import DateTime, ForeignKey, Index, Integer, JSON, String
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import Mapped, mapped_column
from tdservice.app.core.database import Base

class BusinessEmailOutbox(Base):
    __tablename__ = 'business_email_outbox'
    __table_args__ = (
        Index('idx_business_email_outbox_pending', 'status', 'next_attempt_at'),
        Index('idx_business_email_outbox_user', 'usuario_id', 'id'),
    )
    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    event_key: Mapped[str] = mapped_column(String(64), unique=True)
    usuario_id: Mapped[int] = mapped_column(ForeignKey('usuarios.id', ondelete='CASCADE'))
    recipient: Mapped[str] = mapped_column(String(100))
    event: Mapped[str] = mapped_column(String(40))
    solicitud_id: Mapped[int | None] = mapped_column(ForeignKey('solicitudes_actualizacion_identidad.id', ondelete='SET NULL'))
    suscripcion_id: Mapped[int | None] = mapped_column(ForeignKey('suscripciones.id', ondelete='SET NULL'))
    local_id: Mapped[int | None] = mapped_column(ForeignKey('locales_proveedor.id', ondelete='SET NULL'))
    fecha_vencimiento: Mapped[datetime | None] = mapped_column(DateTime())
    umbral: Mapped[int | None] = mapped_column(Integer)
    periodo: Mapped[str | None] = mapped_column(String(10))
    revision: Mapped[str] = mapped_column(String(100))
    details: Mapped[list] = mapped_column(JSON().with_variant(JSONB, 'postgresql'), default=list)
    status: Mapped[str] = mapped_column(String(20), default='pending')
    attempts: Mapped[list] = mapped_column(JSON().with_variant(JSONB, 'postgresql'), default=list)
    next_attempt_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(UTC))
    provider_id: Mapped[str | None] = mapped_column(String(200))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(UTC))
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(UTC))
