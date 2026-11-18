import asyncio
import base64
import hashlib
import hmac
import json
import logging
import os
import uuid
from datetime import UTC, datetime, timedelta
from typing import Any

from fastapi import APIRouter, Depends, Header, HTTPException, Query, Request, Response, status
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from tdservice.app.core.database import SessionLocal, get_db
from tdservice.app.core.permissions import AccionCLAD
from tdservice.app.core.security import (
    get_current_user,
    get_provider,
    require_permission,
)
from tdservice.app.models import Usuario
from tdservice.app.models.Proveedor import LocalProveedor
from tdservice.app.models.PagoChas import PagoChas
from tdservice.app.models.PagoDeuna import EventoPagoDeuna, PagoDeuna, SolicitudPagoDeuna
from tdservice.app.models.Suscripcion import HistorialPago, Plan, SuscripcionNegocio
from tdservice.app.schemas.pagos import (
    AdminHistorialItem,
    AdminSuscripcionItem,
    CheckoutRequest,
    CheckoutResponse,
    MiSuscripcionResponse,
    VerifyPaymentRequest,
    VerifyPaymentResponse,
)
from tdservice.app.services.deuna_service import DeunaService
from tdservice.app.services.subscription_notifications import (
    dispatch_post_commit_push,
    queue_payment_confirmed_notification,
    queue_payment_status_notification,
)
from tdservice.app.utils.subscription_billing import subscription_total
from tdservice.app.utils.subscription_alerts import subscription_warning
from tdservice.app.utils.launch_bonus import resolve_subscription_local, record_local_activation, confirm_local_payment

router = APIRouter(prefix="/pagos", tags=["Pagos (Deuna)"])
logger = logging.getLogger(__name__)
OPEN_DEUNA = ("CREATING", "UNKNOWN", "PENDING")

def _local_for_user(db, current_user, proveedor, local_id=None):
    try:
        return resolve_subscription_local(db, proveedor.id, local_id, current_user.local_operado_id)
    except PermissionError as exc:
        raise HTTPException(status_code=403, detail=str(exc)) from exc


@router.post("/checkout", response_model=CheckoutResponse)
async def checkout(request: CheckoutRequest, current_user: Usuario = Depends(get_current_user), db: Session = Depends(get_db)) -> Any:
    proveedor = get_provider(db, current_user)
    local_id = _local_for_user(db, current_user, proveedor, request.local_id)
    record_local_activation(db, local_id, proveedor.id)
    suscripcion = db.execute(select(SuscripcionNegocio).where(
        SuscripcionNegocio.local_id == local_id,
    ).with_for_update()).scalar_one_or_none()
    if suscripcion is None:
        raise HTTPException(status_code=409, detail="El local no tiene suscripción; revisar catálogo y migraciones")

    existing = None
    key_bound = False
    if request.request_id is not None:
        existing = db.scalar(select(PagoDeuna).join(SolicitudPagoDeuna).where(
            SolicitudPagoDeuna.checkout_key == request.request_id,
        ))
        key_bound = existing is not None
        if existing and existing.suscripcion_id != suscripcion.id:
            raise HTTPException(409, "La solicitud de pago está en uso.")
    if existing is None:
        existing = db.scalar(select(PagoDeuna).where(
            PagoDeuna.suscripcion_id == suscripcion.id,
            PagoDeuna.estado.in_(OPEN_DEUNA),
        ))
    if existing:
        if existing.historial.plan_id != request.plan_id:
            raise HTTPException(409, "Hay un pago DEUNA pendiente para otro plan de este local.")
        if request.request_id is not None and not key_bound:
            db.add(SolicitudPagoDeuna(checkout_key=request.request_id, referencia=existing.referencia))
            try:
                db.commit()
            except IntegrityError as exc:
                db.rollback()
                raise HTTPException(409, "La solicitud de pago está en uso.") from exc
        return _deuna_checkout_response(existing)

    plan = db.query(Plan).filter(Plan.id == request.plan_id).first()
    if not plan or not plan.is_active or not plan.duracion_dias or plan.duracion_dias<=0:
        raise HTTPException(status_code=400, detail="Plan no disponible para compra")
    total = subscription_total(plan.precio)
    internal_ref = f"SUB-{local_id}-{uuid.uuid4().hex[:8].upper()}"
    history = HistorialPago(
        suscripcion_id=suscripcion.id, plan_id=plan.id, duracion_dias=plan.duracion_dias,
        transaccion_id_deuna=internal_ref, monto=total, estado_pago="CREATING",
    )
    payment = PagoDeuna(
        referencia=internal_ref, suscripcion_id=suscripcion.id, historial=history,
        estado="CREATING", next_check_at=datetime.now(UTC) + timedelta(minutes=2),
    )
    try:
        db.add(payment)
        db.flush()
        if request.request_id is not None:
            db.add(SolicitudPagoDeuna(checkout_key=request.request_id, referencia=internal_ref))
        db.commit()
    except IntegrityError as exc:
        db.rollback()
        raise HTTPException(409, "Ya hay una solicitud de pago DEUNA en curso.") from exc

    try:
        payment_response = await DeunaService().request_payment(
            amount=float(total), detail=f"Suscripción local {local_id}: {plan.nombre}",
            transaction_ref=internal_ref,
        )
        deeplink = DeunaService.validate_deeplink(payment_response.get("deeplink"))
    except Exception:
        payment = db.get(PagoDeuna, internal_ref)
        payment.estado = payment.historial.estado_pago = "UNKNOWN"
        payment.next_check_at = datetime.now(UTC)
        _record_deuna_event(db, payment, "CHECKOUT", {}, False)
        db.commit()
        return _deuna_checkout_response(payment)

    payment = db.get(PagoDeuna, internal_ref)
    payment.provider_reference = DeunaService.provider_reference(payment_response)
    payment.expires_at = DeunaService.expires_at(payment_response)
    payment.estado = payment.historial.estado_pago = "PENDING"
    payment.historial.deeplink = deeplink
    payment.next_check_at = datetime.now(UTC)
    _record_deuna_event(db, payment, "CHECKOUT", payment_response, False)
    db.commit()
    return _deuna_checkout_response(payment)


def _deuna_checkout_response(payment: PagoDeuna) -> CheckoutResponse:
    return CheckoutResponse(
        local_id=payment.historial.suscripcion.local_id,
        transaction_id=payment.referencia,
        deeplink=payment.historial.deeplink or "",
        amount=payment.historial.monto,
        status=payment.estado,
        expires_at=payment.expires_at,
        suscripcion_activada=(payment.estado == "APPROVED" and payment.historial.estado_pago == "APPROVED"),
    )


def _record_deuna_event(db: Session, payment: PagoDeuna | None, source: str, payload: dict, signed: bool) -> None:
    encoded = json.dumps(payload, sort_keys=True, separators=(",", ":"), default=str).encode()
    digest = hashlib.sha256(encoded).hexdigest()
    event_key = f"{source}:{payment.referencia if payment else 'unmatched'}:{digest}"
    if db.scalar(select(EventoPagoDeuna.id).where(EventoPagoDeuna.event_key == event_key)):
        return
    db.add(EventoPagoDeuna(
        referencia=payment.referencia if payment else None,
        event_key=event_key, origen=source,
        estado=payment.estado if payment else None,
        provider_status=payment.provider_status if payment else None,
        payload_sha256=digest, firma_verificada=signed, created_at=datetime.now(UTC),
    ))


@router.post("/verify", response_model=VerifyPaymentResponse)
async def verify_payment(
    request: VerifyPaymentRequest,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> Any:
    proveedor = get_provider(db, current_user)

    # FOR UPDATE: si el cliente reintenta /verify sobre el mismo pago (doble
    # tap, timeout que reintenta) mientras la primera llamada todavía está
    # extendiendo fecha_vencimiento, la segunda espera acá y al obtener el
    # lock ve estado_pago ya en APPROVED, en vez de que ambas pasen el
    # chequeo de idempotencia antes de que cualquiera confirme.
    payment = (
        db.query(PagoDeuna)
        .filter(PagoDeuna.referencia == request.transaction_ref)
        .with_for_update()
        .first()
    )

    if not payment:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Transacción no encontrada en el sistema")
    historial = payment.historial

    # No dejar que un proveedor consulte/dispare la verificacion del pago de otro.
    if historial.suscripcion.local.proveedor_id != proveedor.id or (current_user.local_operado_id is not None and historial.suscripcion.local_id != current_user.local_operado_id):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Acceso denegado")

    # Idempotencia: sin este corte, cada llamada a /verify sobre un pago que
    # ya se había aprobado (reintento del cliente, doble tap, timeout que
    # reintenta tras recibir la respuesta pero antes de procesarla) volvía a
    # entrar al bloque de abajo y sumaba otros plan.duracion_dias a
    # fecha_vencimiento -- regalando suscripción gratis por cada verify
    # repetido de un mismo pago ya cobrado una sola vez.
    if payment.estado == "APPROVED" and historial.estado_pago == "APPROVED":
        return VerifyPaymentResponse(
            status="APPROVED",
            mensaje="Pago ya verificado. Consulta el estado actual del local.",
            local_id=historial.suscripcion.local_id,
            bono_dias=historial.bono_dias,
            fecha_inicio_periodo_pagado=historial.fecha_inicio_periodo_pagado,
            fecha_vencimiento=historial.fecha_fin_cobertura,
            suscripcion_activada=True,
        )

    # 2. Consultar el estado real en Deuna
    deuna_service = DeunaService()
    try:
        verification = await deuna_service.verify_payment(transaction_ref=request.transaction_ref)
    except Exception:
        raise HTTPException(status_code=status.HTTP_502_BAD_GATEWAY, detail="No se pudo verificar el pago con DEUNA")
        
    estado_deuna, provider_status = DeunaService.normalize_status(verification)
    payment.provider_status = provider_status
    payment.provider_reference = payment.provider_reference or DeunaService.provider_reference(verification)
    payment.expires_at = payment.expires_at or DeunaService.expires_at(verification)
    
    if estado_deuna == "APPROVED":
        try:
            DeunaService.validate_confirmation(verification, payment.referencia, historial.monto, historial.moneda)
            result = confirm_local_payment(db, historial.id, proveedor.id)
            notif_payload = queue_payment_confirmed_notification(db, historial.id)
        except PermissionError as exc:
            db.rollback()
            raise HTTPException(status_code=403, detail=str(exc)) from exc
        except ValueError as exc:
            db.rollback()
            raise HTTPException(status_code=409, detail=str(exc)) from exc
        payment.estado = "APPROVED"
        _record_deuna_event(db, payment, "VERIFY", verification, False)
        db.commit()
        dispatch_post_commit_push(notif_payload)
        return VerifyPaymentResponse(status="APPROVED", mensaje="Pago exitoso, suscripción del local activada.", suscripcion_activada=True, **result)
    else:
        previous_status = payment.estado
        next_status = estado_deuna
        if next_status != "UNKNOWN" and previous_status != "APPROVED":
            payment.estado = historial.estado_pago = next_status
        notif_payload = None
        if next_status in ("REJECTED", "CANCELLED", "EXPIRED") and previous_status != next_status:
            notif_payload = queue_payment_status_notification(db, historial.id, next_status)
        _record_deuna_event(db, payment, "VERIFY", verification, False)
        db.commit()
        dispatch_post_commit_push(notif_payload)

        return VerifyPaymentResponse(
            local_id=historial.suscripcion.local_id,
            status=payment.estado,
            mensaje=f"El pago se encuentra en estado: {payment.estado}",
            suscripcion_activada=False
        )


@router.post("/webhook", status_code=202)
async def deuna_webhook(
    request: Request,
    x_signature: str | None = Header(default=None, alias="X-Signature"),
    db: Session = Depends(get_db),
) -> Response:
    """Recibe la notificación firmada y reconcilia contra DEUNA.

    El payload nunca activa una suscripción. Solo identifica el intento; la
    activación depende de ``/payment/info`` consultado desde el backend.
    """
    raw = await request.body()
    secret = os.getenv("DEUNA_WEBHOOK_SECRET")
    if not secret or not x_signature:
        raise HTTPException(401, "Notificación no autorizada.")
    expected = base64.b64encode(hmac.new(secret.encode(), raw, hashlib.sha256).digest()).decode()
    if not hmac.compare_digest(expected, x_signature):
        raise HTTPException(401, "Firma de notificación inválida.")
    try:
        payload = json.loads(raw)
        order = payload["order"]
        reference = str(order["order_id"])
    except (KeyError, TypeError, ValueError, json.JSONDecodeError) as exc:
        raise HTTPException(400, "Notificación DEUNA inválida.") from exc
    payment = db.get(PagoDeuna, reference)
    digest = hashlib.sha256(raw).hexdigest()
    if payment is None:
        return Response(status_code=202)
    event_key = f"WEBHOOK:{payment.referencia}:{digest}"
    if not db.scalar(select(EventoPagoDeuna.id).where(EventoPagoDeuna.event_key == event_key)):
        payment.notified_at = datetime.now(UTC)
        payment.next_check_at = datetime.now(UTC)
        _record_deuna_event(db, payment, "WEBHOOK", payload, True)
        db.commit()
    # Releer al proveedor impide que un status o monto del webhook active el plan.
    try:
        await _reconcile_deuna_webhook(db, payment.referencia)
    except Exception:
        db.rollback()
        logger.warning("No se pudo conciliar la notificación DEUNA: reference=%s", reference)
    return Response(status_code=202)


async def _reconcile_deuna_webhook(db: Session, reference: str) -> None:
    payment = db.execute(select(PagoDeuna).where(
        PagoDeuna.referencia == reference,
    ).with_for_update()).scalar_one()
    if payment.estado == "APPROVED":
        return
    verification = await DeunaService().verify_payment(transaction_ref=reference)
    normalized, provider_status = DeunaService.normalize_status(verification)
    payment.provider_status = provider_status
    notif_payload = None
    if normalized == "APPROVED":
        DeunaService.validate_confirmation(
            verification, reference, payment.historial.monto, payment.historial.moneda,
        )
        confirm_local_payment(db, payment.historial_id, payment.historial.suscripcion.proveedor_id)
        payment.estado = "APPROVED"
        notif_payload = queue_payment_confirmed_notification(db, payment.historial_id)
    elif normalized != "UNKNOWN":
        payment.estado = payment.historial.estado_pago = normalized
        if normalized in ("REJECTED", "CANCELLED", "EXPIRED"):
            notif_payload = queue_payment_status_notification(db, payment.historial_id, normalized)
    if payment.estado in OPEN_DEUNA:
        payment.next_check_at = datetime.now(UTC) + timedelta(seconds=15 if normalized == "PENDING" else 60)
    payment.notified_at = None
    _record_deuna_event(db, payment, "VERIFY", verification, True)
    db.commit()
    dispatch_post_commit_push(notif_payload)


async def deuna_reconciliation_worker() -> None:
    """Concilia intentos abiertos y notificaciones aceptadas de forma durable."""
    while True:
        with SessionLocal() as db:
            try:
                now = datetime.now(UTC)
                references = db.scalars(select(PagoDeuna.referencia).where(
                    PagoDeuna.estado.in_(OPEN_DEUNA),
                    PagoDeuna.next_check_at <= now,
                ).order_by(PagoDeuna.next_check_at).limit(20)).all()
                for reference in references:
                    try:
                        await _reconcile_deuna_webhook(db, reference)
                    except Exception:
                        db.rollback()
                        payment = db.get(PagoDeuna, reference)
                        if payment is not None and payment.estado in OPEN_DEUNA:
                            payment.next_check_at = datetime.now(UTC) + timedelta(minutes=2)
                            db.commit()
                        logger.warning("No se pudo conciliar DEUNA: reference=%s", reference)
            except Exception:
                db.rollback()
                logger.exception("Falló el lote de conciliación DEUNA")
        await asyncio.sleep(15)

@router.get("/mi-suscripcion", response_model=MiSuscripcionResponse)
async def mi_suscripcion(
    local_id: int | None = Query(default=None, gt=0),
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> Any:
    """Estado de la matriz/sucursal seleccionada y aviso de vencimiento."""
    proveedor = get_provider(db, current_user)
    local_id = _local_for_user(db, current_user, proveedor, local_id)
    suscripcion = db.query(SuscripcionNegocio).filter(SuscripcionNegocio.local_id == local_id).first()
    if not suscripcion:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="El local no tiene suscripción registrada",
        )

    return _subscription_response(suscripcion)


def _subscription_response(suscripcion):
    _, _, warning = subscription_warning(
        suscripcion.fecha_vencimiento,
        bool(suscripcion.plan and suscripcion.plan.tipo.value == "FREEMIUM"),
    )
    return MiSuscripcionResponse(
        local_id=suscripcion.local_id,
        local_nombre=suscripcion.local.nombre_local,
        plan_nombre=suscripcion.plan.nombre if suscripcion.plan else f"Plan {suscripcion.plan_id}",
        estado=suscripcion.estado_efectivo,
        fecha_vencimiento=suscripcion.fecha_vencimiento,
        dias_restantes=suscripcion.dias_restantes,
        aviso_umbral=suscripcion.aviso_umbral,
        mensaje_renovacion=warning,
        requiere_suscripcion=not suscripcion.permite_ofertar,
    )


@router.get("/mis-suscripciones", response_model=list[MiSuscripcionResponse])
async def mis_suscripciones(current_user: Usuario = Depends(get_current_user), db: Session = Depends(get_db)):
    proveedor = get_provider(db, current_user)
    query = db.query(SuscripcionNegocio).join(LocalProveedor).filter(
        LocalProveedor.proveedor_id == proveedor.id, LocalProveedor.estado == "ACTIVO"
    )
    if current_user.local_operado_id is not None:
        query = query.filter(LocalProveedor.id == current_user.local_operado_id)
    return [_subscription_response(subscription) for subscription in query.order_by(SuscripcionNegocio.local_id).all()]



@router.get("/admin/suscripciones", response_model=list[AdminSuscripcionItem])
async def admin_get_suscripciones(
    db: Session = Depends(get_db),
    _: object = Depends(require_permission("suscripciones", AccionCLAD.LISTAR)),
):
    # Obtenemos todas las suscripciones haciendo un join con Proveedor y Plan
    suscripciones = db.query(SuscripcionNegocio).all()
    resultado = []
    for s in suscripciones:
        resultado.append(AdminSuscripcionItem(
            local_id=s.local_id,
            local_nombre=s.local.nombre_local,
            proveedor_id=s.proveedor_id,
            proveedor_nombre=s.proveedor.nombre_comercial if s.proveedor and s.proveedor.nombre_comercial else f"Proveedor {s.proveedor_id}",
            plan_nombre=s.plan.nombre if s.plan else f"Plan {s.plan_id}",
            estado_suscripcion=s.estado_efectivo,
            fecha_vencimiento=s.fecha_vencimiento
        ))
    return resultado

@router.get("/admin/historial", response_model=list[AdminHistorialItem])
async def admin_get_historial(
    db: Session = Depends(get_db),
    _: object = Depends(require_permission("suscripciones", AccionCLAD.LISTAR)),
):
    # Obtenemos el historial de pagos ordenado por los mas recientes
    from tdservice.app.models.PagoTarjeta import PagoTarjeta
    historial = (
        db.query(HistorialPago, PagoChas.referencia, PagoTarjeta.referencia, PagoDeuna.provider_status)
        .outerjoin(PagoChas, PagoChas.historial_id == HistorialPago.id)
        .outerjoin(PagoTarjeta, PagoTarjeta.historial_id == HistorialPago.id)
        .outerjoin(PagoDeuna, PagoDeuna.historial_id == HistorialPago.id)
        .order_by(HistorialPago.created_at.desc())
        .all()
    )
    resultado = []
    for h, chas_reference, card_reference, deuna_provider_status in historial:
        proveedor_nombre = "Desconocido"
        if h.suscripcion and h.suscripcion.proveedor:
            proveedor_nombre = h.suscripcion.proveedor.nombre_comercial or f"Proveedor {h.suscripcion.proveedor.id}"
        
        tx_id = (
            f"CHAS-{chas_reference}" if chas_reference
            else f"CARD-{card_reference}" if card_reference
            else h.transaccion_id_deuna or "Desconocido"
        )
        resultado.append(AdminHistorialItem(
            transaccion_id=tx_id,
            proveedor_nombre=proveedor_nombre,
            local_nombre=h.suscripcion.local.nombre_local if h.suscripcion and h.suscripcion.local else None,
            plan_nombre=db.get(Plan, h.plan_id).nombre if h.plan_id and db.get(Plan, h.plan_id) else None,
            gateway="CHAS" if chas_reference else "TARJETA" if card_reference else "DEUNA",
            monto=h.monto,
            estado_pago=h.estado_pago,
            provider_status=deuna_provider_status,
            fecha_creacion=h.created_at
        ))
    return resultado
