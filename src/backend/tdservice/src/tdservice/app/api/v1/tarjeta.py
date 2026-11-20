import logging
import os
from datetime import UTC, datetime
from decimal import Decimal
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, Header, HTTPException, Request, Response, status
from pydantic import BaseModel, Field
from sqlalchemy import select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.security import get_current_user, get_provider
from tdservice.app.models import Usuario
from tdservice.app.models.PagoTarjeta import PagoTarjeta, SolicitudPagoTarjeta
from tdservice.app.models.Suscripcion import HistorialPago, Plan, SuscripcionNegocio
from tdservice.app.services.subscription_notifications import (
    dispatch_post_commit_push,
    queue_payment_confirmed_notification,
    queue_payment_status_notification,
)
from tdservice.app.services.tarjeta_service import CardGatewayClient
from tdservice.app.utils.launch_bonus import confirm_local_payment, record_local_activation, resolve_subscription_local
from tdservice.app.utils.subscription_billing import subscription_total

router = APIRouter(prefix="/pagos/tarjeta", tags=["Pagos (Tarjeta)"])
logger = logging.getLogger(__name__)

OPEN_CARD_STATES = ("CREATING", "PENDING")


class CardCheckoutRequest(BaseModel):
    plan_id: int = Field(gt=0)
    local_id: int | None = Field(default=None, gt=0)
    request_id: UUID


class CardProcessPaymentRequest(BaseModel):
    transaction_ref: UUID
    titular: str = Field(min_length=2, max_length=150)
    numero_tarjeta: str = Field(min_length=13, max_length=19)
    mes_expiracion: int = Field(ge=1, le=12)
    anio_expiracion: int = Field(ge=24, le=99)
    cvv: str = Field(min_length=3, max_length=4)


class CardPaymentResponse(BaseModel):
    transaction_id: UUID
    local_id: int
    amount: Decimal
    status: str
    marca_tarjeta: str | None = None
    ultimos_cuatro: str | None = None
    mensaje: str | None = None
    codigo_autorizacion: str | None = None
    suscripcion_activada: bool = False


class CardWebhookPayload(BaseModel):
    event: str
    gateway_reference: str
    status: str
    auth_code: str | None = None


def _build_card_response(payment: PagoTarjeta, mensaje: str | None = None) -> CardPaymentResponse:
    is_approved = payment.estado == "APPROVED" and payment.historial.estado_pago == "APPROVED"
    return CardPaymentResponse(
        transaction_id=payment.referencia,
        local_id=payment.historial.suscripcion.local_id,
        amount=payment.historial.monto,
        status=payment.estado,
        marca_tarjeta=payment.marca_tarjeta,
        ultimos_cuatro=payment.ultimos_cuatro,
        mensaje=mensaje,
        codigo_autorizacion=payment.codigo_autorizacion,
        suscripcion_activada=is_approved,
    )


@router.get("/disponible")
def card_available() -> dict[str, bool]:
    """Informa si el simulador de tarjetas está disponible en este entorno."""
    environment = (os.getenv("ENVIRONMENT") or os.getenv("ENV") or "").strip().lower()
    return {"enabled": environment in {"dev", "development", "local", "test"}}


def require_card_simulator() -> None:
    if not card_available()["enabled"]:
        raise HTTPException(status_code=503, detail="El pago con tarjeta no está disponible en este entorno.")


@router.post("/checkout", response_model=CardPaymentResponse, dependencies=[Depends(require_card_simulator)])
async def card_checkout(
    req: CardCheckoutRequest,
    user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> CardPaymentResponse:
    provider = get_provider(db, user)
    try:
        local_id = resolve_subscription_local(db, provider.id, req.local_id, user.local_operado_id)
    except PermissionError as exc:
        raise HTTPException(status_code=403, detail=str(exc)) from exc

    record_local_activation(db, local_id, provider.id)
    subscription = db.execute(
        select(SuscripcionNegocio).where(SuscripcionNegocio.local_id == local_id).with_for_update()
    ).scalar_one_or_none()
    if subscription is None:
        raise HTTPException(status_code=409, detail="El local no tiene una suscripción disponible.")

    # Idempotencia por request_id
    existing = db.scalar(
        select(PagoTarjeta).join(SolicitudPagoTarjeta).where(SolicitudPagoTarjeta.checkout_key == req.request_id)
    )
    key_bound = existing is not None
    if existing and existing.suscripcion_id != subscription.id:
        raise HTTPException(status_code=409, detail="La solicitud de pago está en uso.")

    if existing is None:
        existing = db.scalar(
            select(PagoTarjeta).where(
                PagoTarjeta.suscripcion_id == subscription.id, PagoTarjeta.estado.in_(OPEN_CARD_STATES)
            )
        )

    if existing:
        if existing.historial.plan_id != req.plan_id:
            raise HTTPException(status_code=409, detail="Hay un pago pendiente para otro plan de este local.")
        if not key_bound:
            db.add(SolicitudPagoTarjeta(checkout_key=req.request_id, referencia=existing.referencia))
            try:
                db.commit()
            except IntegrityError as exc:
                db.rollback()
                raise HTTPException(status_code=409, detail="La solicitud de pago está en uso.") from exc
        return _build_card_response(existing, mensaje="Solicitud de pago recuperada.")

    plan = db.get(Plan, req.plan_id)
    if not plan or not plan.is_active or not plan.duracion_dias or plan.duracion_dias <= 0:
        raise HTTPException(status_code=400, detail="Plan no disponible para compra.")
    amount = subscription_total(plan.precio)
    if not 0 < amount <= Decimal("999999.99"):
        raise HTTPException(status_code=400, detail="El precio del plan está fuera del rango permitido.")

    history = HistorialPago(
        suscripcion_id=subscription.id,
        plan_id=plan.id,
        duracion_dias=plan.duracion_dias,
        monto=amount,
        estado_pago="CREATING",
    )
    reference = uuid4()
    try:
        db.add(history)
        db.flush()
        db.add(
            PagoTarjeta(
                referencia=reference,
                historial_id=history.id,
                suscripcion_id=subscription.id,
                marca_tarjeta="PENDING",
                ultimos_cuatro="0000",
                titular="",
                estado="PENDING",
            )
        )
        db.flush()
        db.add(SolicitudPagoTarjeta(checkout_key=req.request_id, referencia=reference))
        db.commit()
    except IntegrityError as exc:
        db.rollback()
        raise HTTPException(status_code=409, detail="Ya hay una solicitud de pago en curso.") from exc

    payment = db.get(PagoTarjeta, reference)
    return _build_card_response(payment, mensaje="Sesión de pago con tarjeta creada.")


@router.post("/process", response_model=CardPaymentResponse, dependencies=[Depends(require_card_simulator)])
async def card_process_payment(
    req: CardProcessPaymentRequest,
    user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> CardPaymentResponse:
    provider = get_provider(db, user)
    payment = db.get(PagoTarjeta, req.transaction_ref)
    if payment is None:
        raise HTTPException(status_code=404, detail="No se encontró el intento de pago.")

    try:
        resolve_subscription_local(db, provider.id, payment.historial.suscripcion.local_id, user.local_operado_id)
    except PermissionError as exc:
        raise HTTPException(status_code=403, detail="Acceso denegado a este pago.") from exc

    if payment.estado == "APPROVED":
        return _build_card_response(payment, mensaje="El pago ya fue aprobado previamente.")

    client = CardGatewayClient()
    result = client.process_charge(
        reference=payment.referencia,
        amount=payment.historial.monto,
        card_holder=req.titular,
        card_number=req.numero_tarjeta,
        exp_month=req.mes_expiracion,
        exp_year=req.anio_expiracion,
        cvv=req.cvv,
    )

    # NUNCA persistir PAN ni CVV. Solo metadatos auditables.
    payment.marca_tarjeta = result.brand
    payment.ultimos_cuatro = result.last_four
    payment.titular = req.titular[:150]
    payment.gateway_reference = result.gateway_ref
    payment.codigo_autorizacion = result.auth_code
    payment.estado = result.status

    notif_payload = None
    if result.approved:
        confirm_local_payment(db, payment.historial_id, provider.id)
        notif_payload = queue_payment_confirmed_notification(db, payment.historial_id)
        msg = "Pago con tarjeta aprobado y suscripción activada."
    else:
        payment.historial.estado_pago = result.status
        if result.status in ("REJECTED", "FAILED"):
            notif_payload = queue_payment_status_notification(db, payment.historial_id, result.status, reason=result.error_message)
        msg = result.error_message or "Pago con tarjeta rechazado."

    db.commit()
    if notif_payload:
        dispatch_post_commit_push(notif_payload)

    return _build_card_response(payment, mensaje=msg)


@router.post("/verify", response_model=CardPaymentResponse)
async def card_verify(
    transaction_ref: UUID,
    user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> CardPaymentResponse:
    provider = get_provider(db, user)
    payment = db.get(PagoTarjeta, transaction_ref)
    if payment is None:
        raise HTTPException(status_code=404, detail="No se encontró el pago.")
    try:
        resolve_subscription_local(db, provider.id, payment.historial.suscripcion.local_id, user.local_operado_id)
    except PermissionError as exc:
        raise HTTPException(status_code=403, detail="Acceso denegado al pago.") from exc
    return _build_card_response(payment)


@router.post("/webhook", status_code=202, dependencies=[Depends(require_card_simulator)])
async def card_webhook(
    request: Request,
    db: Session = Depends(get_db),
    x_signature: str | None = Header(default=None, alias="X-Signature"),
) -> Response:
    body = await request.body()
    client = CardGatewayClient()
    if not client.verify_webhook_signature(body, x_signature):
        raise HTTPException(status_code=401, detail="Firma de webhook no válida.")

    import json
    try:
        data = json.loads(body.decode("utf-8"))
        payload = CardWebhookPayload(**data)
    except Exception as exc:
        raise HTTPException(status_code=400, detail="Cuerpo de webhook inválido.") from exc

    payment = db.scalar(select(PagoTarjeta).where(PagoTarjeta.gateway_reference == payload.gateway_reference))
    if payment:
        payment.notified_at = datetime.now(UTC)
        if payload.status == "APPROVED" and payment.estado != "APPROVED":
            confirm_local_payment(db, payment.historial_id, payment.historial.suscripcion.proveedor_id)
            notif_payload = queue_payment_confirmed_notification(db, payment.historial_id)
            payment.estado = "APPROVED"
            payment.codigo_autorizacion = payload.auth_code
            db.commit()
            dispatch_post_commit_push(notif_payload)
        elif payload.status in ("REJECTED", "REFUNDED"):
            payment.estado = payload.status
            payment.historial.estado_pago = payload.status
            notif_payload = queue_payment_status_notification(db, payment.historial_id, payload.status)
            db.commit()
            dispatch_post_commit_push(notif_payload)
        else:
            db.commit()

    return Response(status_code=status.HTTP_202_ACCEPTED)
