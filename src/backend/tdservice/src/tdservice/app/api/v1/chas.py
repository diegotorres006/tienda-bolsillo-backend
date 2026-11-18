import asyncio
import logging
import os
from datetime import UTC, datetime, timedelta
from decimal import Decimal
from secrets import compare_digest
from uuid import UUID, uuid4

import httpx
from fastapi import APIRouter, Depends, Header, HTTPException, Response
from pydantic import BaseModel, Field
from sqlalchemy import select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.security import get_current_user, get_provider
from tdservice.app.models import Usuario
from tdservice.app.models.PagoChas import PagoChas, SolicitudPagoChas
from tdservice.app.models.Suscripcion import HistorialPago, Plan, SuscripcionNegocio
from tdservice.app.services.chas_checkout import OPEN, chas_client, new_checkouts_enabled, refresh_payment
from tdservice.app.services.chas_service import ChasError
from tdservice.app.utils.launch_bonus import record_local_activation, resolve_subscription_local
from tdservice.app.utils.subscription_billing import subscription_total

router = APIRouter(prefix="/pagos/chas", tags=["Pagos (CHAS)"])
logger = logging.getLogger(__name__)


class CheckoutRequest(BaseModel):
    plan_id: int = Field(gt=0)
    local_id: int | None = Field(default=None, gt=0)
    request_id: UUID


class VerifyRequest(BaseModel):
    transaction_ref: UUID


class CheckoutResponse(BaseModel):
    transaction_id: UUID
    local_id: int
    amount: Decimal
    status: str
    qr_base64: str | None
    expires_at: datetime | None
    suscripcion_activada: bool


class NotificationRequest(BaseModel):
    orderId: str = Field(min_length=1, max_length=128)


def checkout_response(payment: PagoChas) -> CheckoutResponse:
    show_image = (
        payment.estado == "PENDING" and payment.expires_at is not None
        and payment.expires_at > datetime.now(UTC)
    )
    return CheckoutResponse(
        transaction_id=payment.referencia, local_id=payment.historial.suscripcion.local_id,
        amount=payment.historial.monto, status=payment.estado,
        qr_base64=payment.qr_base64 if show_image else None, expires_at=payment.expires_at,
        suscripcion_activada=payment.estado == "APPROVED" and payment.historial.estado_pago == "APPROVED",
    )


@router.get("/disponible")
def available() -> dict[str, bool]:
    return {"enabled": new_checkouts_enabled() and chas_client() is not None}


@router.post("/checkout", response_model=CheckoutResponse)
async def checkout(
    request: CheckoutRequest,
    user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> CheckoutResponse:
    provider = get_provider(db, user)
    try:
        local_id = resolve_subscription_local(db, provider.id, request.local_id, user.local_operado_id)
    except PermissionError as exc:
        raise HTTPException(403, str(exc)) from exc

    record_local_activation(db, local_id, provider.id)
    subscription = db.execute(select(SuscripcionNegocio).where(
        SuscripcionNegocio.local_id == local_id,
    ).with_for_update()).scalar_one_or_none()
    if subscription is None:
        raise HTTPException(409, "El local no tiene una suscripción disponible.")

    existing = db.scalar(select(PagoChas).join(SolicitudPagoChas).where(
        SolicitudPagoChas.checkout_key == request.request_id,
    ))
    key_bound = existing is not None
    if existing and existing.suscripcion_id != subscription.id:
        raise HTTPException(409, "La solicitud de pago está en uso.")
    if existing is None:
        existing = db.scalar(select(PagoChas).where(
            PagoChas.suscripcion_id == subscription.id, PagoChas.estado.in_(OPEN),
        ))
    if existing:
        if existing.historial.plan_id != request.plan_id:
            raise HTTPException(409, "Hay un pago pendiente para otro plan de este local.")
        if not key_bound:
            db.add(SolicitudPagoChas(checkout_key=request.request_id, referencia=existing.referencia))
            try:
                db.commit()
            except IntegrityError as exc:
                db.rollback()
                raise HTTPException(409, "La solicitud de pago está en uso.") from exc
        return checkout_response(existing)

    service = chas_client()
    if service is None or not new_checkouts_enabled():
        raise HTTPException(503, "Los pagos CHAS no están disponibles en este momento.")
    plan = db.get(Plan, request.plan_id)
    if not plan or not plan.is_active or not plan.duracion_dias or plan.duracion_dias <= 0:
        raise HTTPException(400, "Plan no disponible para compra.")
    amount = subscription_total(plan.precio)
    if not 0 < amount <= Decimal("999999.99"):
        raise HTTPException(400, "El precio del plan está fuera del rango permitido.")
    history = HistorialPago(suscripcion_id=subscription.id, plan_id=plan.id,
                            duracion_dias=plan.duracion_dias, monto=amount, estado_pago="CREATING")
    reference = uuid4()
    try:
        db.add(history)
        db.flush()
        db.add(PagoChas(referencia=reference,
                        historial_id=history.id, suscripcion_id=subscription.id, estado="CREATING",
                        next_check_at=datetime.now(UTC) + timedelta(minutes=2)))
        db.flush()
        db.add(SolicitudPagoChas(checkout_key=request.request_id, referencia=reference))
        db.commit()
    except IntegrityError as exc:
        db.rollback()
        raise HTTPException(409, "Ya hay una solicitud de pago en curso.") from exc

    try:
        async with asyncio.timeout(20), httpx.AsyncClient(timeout=8, trust_env=False) as client:
            qr = await service.create(client, reference, amount)
    except (ChasError, TimeoutError):
        logger.warning("CHAS creation could not be confirmed: reference=%s", reference)
        qr = None
    payment = db.get(PagoChas, reference)
    if qr:
        payment.order_id, payment.qr_base64, payment.expires_at = qr.order_id, qr.image, qr.expires_at
        payment.next_check_at = datetime.now(UTC)
    payment.estado = payment.historial.estado_pago = "PENDING" if qr else "UNKNOWN"
    db.commit()
    return checkout_response(payment)


@router.post("/verify", response_model=CheckoutResponse)
async def verify(
    request: VerifyRequest,
    user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> CheckoutResponse:
    provider = get_provider(db, user)
    payment = db.get(PagoChas, request.transaction_ref)
    if payment is None:
        raise HTTPException(404, "No se encontró el pago.")
    try:
        resolve_subscription_local(db, provider.id, payment.historial.suscripcion.local_id, user.local_operado_id)
    except PermissionError as exc:
        raise HTTPException(404, "No se encontró el pago.") from exc
    return checkout_response(await refresh_payment(db, request.transaction_ref, force=True))


@router.post("/webhook", status_code=202)
def webhook(
    request: NotificationRequest,
    api_key: str | None = Header(default=None),
    db: Session = Depends(get_db),
) -> Response:
    secret = os.getenv("CHAS_WEBHOOK_KEY")
    if not secret or not api_key or not compare_digest(api_key.encode(), secret.encode()):
        raise HTTPException(401, "Notificación no autorizada.")
    db.execute(update(PagoChas).where(PagoChas.order_id == request.orderId).values(notified_at=datetime.now(UTC)))
    db.commit()
    return Response(status_code=202)
