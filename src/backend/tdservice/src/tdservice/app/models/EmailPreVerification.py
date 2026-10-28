from datetime import datetime

from sqlalchemy import JSON, TIMESTAMP, Integer, String
from sqlalchemy.orm import Mapped, mapped_column

from tdservice.app.core.database import Base


class EmailPreVerification(Base):
    __tablename__ = "email_pre_verification"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    email: Mapped[str] = mapped_column(String(100), unique=True, nullable=False)
    verification_code: Mapped[str] = mapped_column(String(6), nullable=False)
    code_expires_at: Mapped[datetime] = mapped_column(TIMESTAMP, nullable=False)
    user_data: Mapped[dict] = mapped_column(JSON, nullable=False)
    created_at: Mapped[datetime] = mapped_column(TIMESTAMP, default=datetime.now)
    intentos_fallidos: Mapped[int] = mapped_column(Integer, default=0, server_default="0")