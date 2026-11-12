import logging
import re
import threading

from fastapi import APIRouter, Depends, Request, status
from pydantic import BaseModel, EmailStr, Field, field_validator
from sqlalchemy import text
from sqlalchemy.orm import Session

from tdservice.app.core.database import SessionLocal, get_db
from tdservice.app.core.rate_limit import check_rate_limit
from tdservice.app.services.email_service import EmailService

logger = logging.getLogger(__name__)
router = APIRouter(prefix="/contact", tags=["Contacto Público"])

_PHONE_ALLOWED = re.compile(r"^\+?[\d ()-]+$")


class PublicContactPayload(BaseModel):
    interest: str = Field(..., min_length=2, max_length=150)
    businessName: str = Field(..., min_length=2, max_length=120)
    fullName: str = Field(..., min_length=2, max_length=120)
    email: EmailStr
    phone: str = Field(..., min_length=7, max_length=24)
    requestId: str | None = Field(default=None, max_length=64)

    @field_validator("interest", "businessName", "fullName")
    @classmethod
    def _strip_non_empty(cls, value: str) -> str:
        cleaned = value.strip()
        if not cleaned:
            raise ValueError("Este campo es obligatorio.")
        return cleaned

    @field_validator("phone")
    @classmethod
    def _validate_phone(cls, value: str) -> str:
        cleaned = value.strip()
        digits = re.sub(r"\D", "", cleaned)
        if not _PHONE_ALLOWED.fullmatch(cleaned) or not (7 <= len(digits) <= 15):
            raise ValueError("Introduce un número de celular válido.")
        return cleaned


def _client_ip(request: Request) -> str:
    forwarded = request.headers.get("x-forwarded-for")
    if forwarded:
        return forwarded.split(",")[0].strip() or "unknown"
    return request.client.host if request.client else "unknown"


def _dispatch_contact_notification(row_id: int, payload: PublicContactPayload) -> None:
    try:
        service = EmailService()
        if not (service.api_url or "").strip() and (service.api_key or "").strip() == "":
            return
        body = (
            f"Asunto: {payload.interest}\n"
            f"Mi Negocio: {payload.businessName}\n"
            f"Nombre y Apellido: {payload.fullName}\n"
            f"Correo: {payload.email}\n"
            f"Celular: {payload.phone}\n"
        )
        sent = service.send_plain_email(
            to_email="marketing@tiendabolsillo.com",
            subject=f"Contacto web: {payload.interest}",
            text_body=body,
        )
        if sent:
            db = SessionLocal()
            try:
                db.execute(
                    text("UPDATE mensajes_contacto SET email_enviado = TRUE WHERE id = :id"),
                    {"id": row_id},
                )
                db.commit()
            finally:
                db.close()
    except Exception:
        logger.warning("No se pudo despachar correo de contacto web", exc_info=True)


@router.post("", status_code=status.HTTP_201_CREATED, summary="Enviar mensaje desde formulario público")
def submit_public_contact(
    payload: PublicContactPayload,
    request: Request,
    db: Session = Depends(get_db),
):
    ip = _client_ip(request)
    if payload.requestId:
        existing = db.execute(
            text("SELECT id FROM mensajes_contacto WHERE request_id = :rid"),
            {"rid": payload.requestId},
        ).scalar_one_or_none()
        if existing is not None:
            return {
                "ok": True,
                "id": existing,
                "message": "Mensaje enviado a marketing@tiendabolsillo.com. Gracias por contactarnos.",
            }

    check_rate_limit(
        f"public-contact:ip:{ip}",
        max_requests=10,
        window_segundos=300,
        mensaje="Espera unos minutos antes de enviar otra consulta.",
    )

    row_id = db.execute(
        text(
            """
            INSERT INTO mensajes_contacto
                (request_id, asunto, nombre_negocio, nombre_completo, email, telefono, ip_address)
            VALUES
                (:request_id, :asunto, :nombre_negocio, :nombre_completo, :email, :telefono, :ip_address)
            RETURNING id
            """
        ),
        {
            "request_id": payload.requestId,
            "asunto": payload.interest,
            "nombre_negocio": payload.businessName,
            "nombre_completo": payload.fullName,
            "email": str(payload.email).strip().lower(),
            "telefono": payload.phone,
            "ip_address": ip,
        },
    ).scalar_one()
    db.commit()

    threading.Thread(
        target=_dispatch_contact_notification, args=(row_id, payload), daemon=True
    ).start()

    return {
        "ok": True,
        "id": row_id,
        "message": "Mensaje enviado a marketing@tiendabolsillo.com. Gracias por contactarnos.",
    }
