from datetime import datetime

from sqlalchemy import Boolean, CheckConstraint, Integer, String, Text, TIMESTAMP
from sqlalchemy.orm import Mapped, mapped_column

from tdservice.app.core.database import Base


class BusinessEmailVerification(Base):
    """Estado temporal de pre-verificación de correo para registro Mi Negocio."""

    __tablename__ = "business_email_verifications"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    email: Mapped[str] = mapped_column(String(100), unique=True, nullable=False)
    challenge_hash: Mapped[str] = mapped_column(String(64), nullable=False)
    code_hmac: Mapped[str] = mapped_column(String(64), nullable=False)
    code_expires_at: Mapped[datetime] = mapped_column(TIMESTAMP, nullable=False)
    password_hash: Mapped[str] = mapped_column(String(255), nullable=False)
    telefono: Mapped[str] = mapped_column(String(20), nullable=False)
    acepta_terminos: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    acepta_uso_datos: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    intentos_fallidos: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default="0"
    )
    last_sent_at: Mapped[datetime] = mapped_column(TIMESTAMP, nullable=False)
    verified_at: Mapped[datetime | None] = mapped_column(TIMESTAMP, nullable=True)
    proof_hash: Mapped[str | None] = mapped_column(String(64), nullable=True)
    proof_expires_at: Mapped[datetime | None] = mapped_column(TIMESTAMP, nullable=True)
    delivery_status: Mapped[str] = mapped_column(
        String(20), nullable=False, default="pending", server_default="pending"
    )
    delivery_error: Mapped[str | None] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        TIMESTAMP, nullable=False, default=datetime.now
    )
    updated_at: Mapped[datetime] = mapped_column(
        TIMESTAMP, nullable=False, default=datetime.now, onupdate=datetime.now
    )


class BusinessEmailVerificationHistory(Base):
    __tablename__ = "business_email_verification_history"
    __table_args__ = (
        CheckConstraint(
            "status IN ('pending', 'uncertain', 'sent', 'failed')",
            name="ck_business_email_verification_history_status",
        ),
    )

    challenge_hash: Mapped[str] = mapped_column(String(64), primary_key=True)
    email: Mapped[str] = mapped_column(String(100), nullable=False)
    issued_at: Mapped[datetime] = mapped_column(TIMESTAMP, nullable=False)
    attempted_at: Mapped[datetime | None] = mapped_column(TIMESTAMP)
    finished_at: Mapped[datetime | None] = mapped_column(TIMESTAMP)
    status: Mapped[str] = mapped_column(String(20), nullable=False, server_default="pending")
