import enum
from datetime import datetime

from sqlalchemy import Boolean, ForeignKey, String, Text
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import Mapped, mapped_column

from tdservice.app.core.database import Base


class TipoNotificacion(str, enum.Enum):
    CALL_INCOMING   = "CALL_INCOMING"
    CALL_MISSED     = "CALL_MISSED"
    CALL_REJECTED   = "CALL_REJECTED"
    NEW_OFFER       = "NEW_OFFER"
    OFFER_UPDATED   = "OFFER_UPDATED"
    NEW_REQUEST     = "NEW_REQUEST"
    REQUEST_UPDATED = "REQUEST_UPDATED"
    OFFER_ACCEPTED  = "OFFER_ACCEPTED"
    TRANSACTION_VALIDATED  = "TRANSACTION_VALIDATED"
    TRANSACTION_REJECTED   = "TRANSACTION_REJECTED"
    DELIVERY_CONFIRMED        = "DELIVERY_CONFIRMED"
    DELIVERY_STATUS_UPDATED   = "DELIVERY_STATUS_UPDATED"
    DELIVERY_CONFIRMATION_REMINDER_CLIENT = "DELIVERY_CONFIRMATION_REMINDER_CLIENT"
    DELIVERY_PREPARATION_REMINDER_PROVIDER = "DELIVERY_PREPARATION_REMINDER_PROVIDER"
    NEW_PAYMENT_VOUCHER       = "NEW_PAYMENT_VOUCHER"
    NEW_LOCAL_PAYMENT_ORDER   = "NEW_LOCAL_PAYMENT_ORDER"
    ORDER_CONFIRMED           = "ORDER_CONFIRMED"
    PAYMENT_SUBMITTED         = "PAYMENT_SUBMITTED"
    LOW_RATING_RECEIVED       = "LOW_RATING_RECEIVED"
    RESERVATION_EXPIRED       = "RESERVATION_EXPIRED"
    RESERVATION_EXPIRING      = "RESERVATION_EXPIRING"
    ORDER_AWAITING_PROVIDER   = "ORDER_AWAITING_PROVIDER"
    ORDER_CONFIRMED_BY_PROVIDER = "ORDER_CONFIRMED_BY_PROVIDER"
    ORDER_DECLINED_BY_PROVIDER  = "ORDER_DECLINED_BY_PROVIDER"
    DELIVERY_REGISTERED       = "DELIVERY_REGISTERED"
    DISPUTE_OPENED            = "DISPUTE_OPENED"
    ORDER_AUTO_CLOSED         = "ORDER_AUTO_CLOSED"
    DISPUTE_RESOLVED          = "DISPUTE_RESOLVED"
    REQUEST_EXPIRED           = "REQUEST_EXPIRED"
    IDENTITY_APPROVED         = "IDENTITY_APPROVED"
    IDENTITY_REJECTED         = "IDENTITY_REJECTED"
    PROVIDER_IDENTITY_APPROVED = "PROVIDER_IDENTITY_APPROVED"
    PROVIDER_IDENTITY_REJECTED = "PROVIDER_IDENTITY_REJECTED"
    PROVIDER_ACCOUNT_APPROVED  = "PROVIDER_ACCOUNT_APPROVED"
    PROVIDER_ACCOUNT_REJECTED  = "PROVIDER_ACCOUNT_REJECTED"
    OFFER_RETRACTED           = "OFFER_RETRACTED"
    OFFER_CANCELLED_ACCOUNT_CLOSED = "OFFER_CANCELLED_ACCOUNT_CLOSED"
    OFFER_WITHDRAWN_ACCOUNT_CLOSED = "OFFER_WITHDRAWN_ACCOUNT_CLOSED"
    OFFER_CANCELLED_REQUEST_CLOSED = "OFFER_CANCELLED_REQUEST_CLOSED"
    INTERNAL_NOTE_ADDED       = "INTERNAL_NOTE_ADDED"
    TRANSFER_PROPOSED         = "TRANSFER_PROPOSED"
    TRANSFER_RESOLVED         = "TRANSFER_RESOLVED"
    TRANSFER_UNATTENDED       = "TRANSFER_UNATTENDED"
    SUBSCRIPTION_PAYMENT_CONFIRMED = "SUBSCRIPTION_PAYMENT_CONFIRMED"
    SUBSCRIPTION_PAYMENT_REJECTED  = "SUBSCRIPTION_PAYMENT_REJECTED"
    SUBSCRIPTION_PAYMENT_REFUNDED  = "SUBSCRIPTION_PAYMENT_REFUNDED"
    SUBSCRIPTION_EXPIRATION_REMINDER = "SUBSCRIPTION_EXPIRATION_REMINDER"
    CHAT_MESSAGE    = "CHAT_MESSAGE"
    GENERAL         = "GENERAL"


class Notificacion(Base):
    """Notificación persistente asociada a un usuario destinatario."""

    __tablename__ = "notificaciones"

    id: Mapped[int] = mapped_column(primary_key=True)
    usuario_id: Mapped[int] = mapped_column(
        ForeignKey("usuarios.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    title: Mapped[str] = mapped_column(String(255), nullable=False)
    body: Mapped[str] = mapped_column(Text, nullable=False)
    # Almacenado como varchar para evitar migración de tipo ENUM en Postgres
    type: Mapped[str] = mapped_column(
        String(50),
        nullable=False,
        default=TipoNotificacion.GENERAL,
    )
    data: Mapped[dict | None] = mapped_column(JSONB, nullable=True)
    target_route: Mapped[str | None] = mapped_column(String(500), nullable=True)
    is_read: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    es_finalizada: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    created_at: Mapped[datetime] = mapped_column(default=datetime.now)
