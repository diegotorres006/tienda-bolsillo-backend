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
from sqlalchemy import select, update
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
    detail = f"Suscripción local {local_id}: {plan.nombre}"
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
            amount=float(total), detail=detail,
            transaction_ref=internal_ref,
        )
        deeplink = DeunaService.validate_deeplink(payment_response.get("deeplink"))
    except Exception:
        payment, history = _locked_deuna_rows(db, internal_ref)
        if payment.estado == "CREATING" and history.estado_pago != "APPROVED":
            payment.estado = history.estado_pago = "UNKNOWN"
            payment.next_check_at = datetime.now(UTC)
        _record_deuna_event(db, payment, "CHECKOUT", {}, False)
        db.commit()
        return _deuna_checkout_response(payment)

    payment, history = _locked_deuna_rows(db, internal_ref)
    if payment.estado in OPEN_DEUNA and history.estado_pago != "APPROVED":
        payment.provider_reference = payment.provider_reference or DeunaService.provider_reference(payment_response)
        payment.expires_at = payment.expires_at or DeunaService.expires_at(payment_response)
        payment.estado = history.estado_pago = "PENDING"
        history.deeplink = deeplink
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


def _record_deuna_event(db: Session, payment: PagoDeuna, source: str, payload: dict, signed: bool) -> bool:
    encoded = json.dumps(payload, sort_keys=True, separators=(",", ":"), default=str).encode()
    digest = hashlib.sha256(encoded).hexdigest()
    event_key = f"{source}:{payment.referencia}:{digest}"
    if db.scalar(select(EventoPagoDeuna.id).where(EventoPagoDeuna.event_key == event_key)):
        return False
    db.add(EventoPagoDeuna(
        referencia=payment.referencia,
        event_key=event_key, origen=source,
        estado=payment.estado,
        provider_status=payment.provider_status,
        payload_sha256=digest, firma_verificada=signed, created_at=datetime.now(UTC),
    ))
    return True


def _locked_deuna_rows(db: Session, reference: str) -> tuple[PagoDeuna, HistorialPago]:
    payment = db.get(PagoDeuna, reference, with_for_update=True, populate_existing=True)
    if payment is None:
        raise HTTPException(status_code=404, detail="Transacción no encontrada en el sistema")
    # Contabilidad también bloquea historial antes de cambiar la suscripción.
    history = db.get_one(HistorialPago, payment.historial_id, with_for_update=True, populate_existing=True)
    return payment, history


def _require_deuna_owner(payment: PagoDeuna, provider_id: int, local_id: int | None) -> None:
    subscription = payment.historial.suscripcion
    if subscription.local.proveedor_id != provider_id or (
        local_id is not None and subscription.local_id != local_id
    ):
        raise HTTPException(status_code=403, detail="Acceso denegado")


def _verified_deuna_response(payment: PagoDeuna) -> VerifyPaymentResponse:
    history = payment.historial
    return VerifyPaymentResponse(
        status="APPROVED",
        mensaje="Pago ya verificado. Consulta el estado actual del local.",
        local_id=history.suscripcion.local_id,
        bono_dias=history.bono_dias,
        fecha_inicio_periodo_pagado=history.fecha_inicio_periodo_pagado,
        fecha_vencimiento=history.fecha_fin_cobertura,
        suscripcion_activada=True,
    )


def _apply_deuna_result(
    reference: str, verification: dict, actor: tuple[int, int | None] | None = None,
) -> VerifyPaymentResponse:
    with SessionLocal() as db:
        payment, history = _locked_deuna_rows(db, reference)
        if actor is not None:
            _require_deuna_owner(payment, *actor)

        if payment.estado == "APPROVED" and (actor is None or history.estado_pago == "APPROVED"):
            return _verified_deuna_response(payment)

        normalized, provider_status = DeunaService.normalize_status(verification)
        previous = payment.estado
        stale_pending = normalized == "PENDING" and previous not in OPEN_DEUNA
        if not stale_pending:
            payment.provider_status = provider_status
        payment.provider_reference = payment.provider_reference or DeunaService.provider_reference(verification)
        payment.expires_at = payment.expires_at or DeunaService.expires_at(verification)

        notification = None
        if normalized == "APPROVED":
            provider_id = actor[0] if actor is not None else history.suscripcion.proveedor_id
            DeunaService.validate_confirmation(verification, reference, history.monto, history.moneda)
            result = confirm_local_payment(db, history.id, provider_id)
            notification = queue_payment_confirmed_notification(db, history.id)
            payment.estado = "APPROVED"
            response = VerifyPaymentResponse(
                status="APPROVED", mensaje="Pago exitoso, suscripción del local activada.",
                suscripcion_activada=True, **result,
            )
        else:
            if normalized != "UNKNOWN" and not stale_pending and previous != "APPROVED" and history.estado_pago != "APPROVED":
                payment.estado = history.estado_pago = normalized
                if normalized in ("REJECTED", "CANCELLED", "EXPIRED") and previous != normalized:
                    notification = queue_payment_status_notification(db, history.id, normalized)
            response = VerifyPaymentResponse(
                local_id=history.suscripcion.local_id,
                status=payment.estado,
                mensaje=f"El pago se encuentra en estado: {payment.estado}",
                suscripcion_activada=False,
            )

        if actor is None:
            if payment.estado in OPEN_DEUNA:
                payment.next_check_at = datetime.now(UTC) + timedelta(seconds=15 if normalized == "PENDING" else 60)
            payment.notified_at = None
        _record_deuna_event(db, payment, "VERIFY", verification, actor is None)
        db.commit()
    dispatch_post_commit_push(notification)
    return response


@router.post("/verify", response_model=VerifyPaymentResponse)
async def verify_payment(
    request: VerifyPaymentRequest,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> Any:
    reference = request.transaction_ref
    actor = (get_provider(db, current_user).id, current_user.local_operado_id)
    payment = db.get(PagoDeuna, reference)
    if payment is None:
        raise HTTPException(status_code=404, detail="Transacción no encontrada en el sistema")
    _require_deuna_owner(payment, *actor)
    if payment.estado == "APPROVED" and payment.historial.estado_pago == "APPROVED":
        return _verified_deuna_response(payment)

    # No mantener transacciones de lectura durante la espera de DEUNA.
    db.rollback()
    try:
        verification = await DeunaService().verify_payment(transaction_ref=reference)
    except Exception:
        raise HTTPException(status_code=502, detail="No se pudo verificar el pago con DEUNA")

    try:
        return await asyncio.to_thread(_apply_deuna_result, reference, verification, actor)
    except PermissionError as exc:
        raise HTTPException(status_code=403, detail=str(exc)) from exc
    except ValueError as exc:
        raise HTTPException(status_code=409, detail=str(exc)) from exc


@router.post("/webhook", status_code=202)
async def deuna_webhook(
    request: Request,
    x_signature: str | None = Header(default=None, alias="X-Signature"),
    db: Session = Depends(get_db),
) -> Response:
    """Una notificación firmada identifica el intento; DEUNA confirma su estado."""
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
    payment = db.get(PagoDeuna, reference, with_for_update=True)
    if payment is None:
        return Response(status_code=202)
    if _record_deuna_event(db, payment, "WEBHOOK", payload, True):
        payment.notified_at = payment.next_check_at = datetime.now(UTC)
    should_reconcile = payment.estado != "APPROVED"
    db.commit()

    if should_reconcile:
        try:
            await _reconcile_deuna(reference)
        except Exception:
            logger.warning("No se pudo conciliar la notificación DEUNA: reference=%s", reference)
    return Response(status_code=202)


async def _reconcile_deuna(reference: str) -> None:
    verification = await DeunaService().verify_payment(transaction_ref=reference)
    await asyncio.to_thread(_apply_deuna_result, reference, verification)


def _due_deuna_references() -> list[str]:
    with SessionLocal() as db:
        return list(db.scalars(select(PagoDeuna.referencia).where(
            PagoDeuna.estado.in_(OPEN_DEUNA),
            PagoDeuna.next_check_at <= datetime.now(UTC),
        ).order_by(PagoDeuna.next_check_at).limit(20)))


def _defer_deuna_retry(reference: str) -> None:
    with SessionLocal() as db, db.begin():
        db.execute(update(PagoDeuna).where(
            PagoDeuna.referencia == reference, PagoDeuna.estado.in_(OPEN_DEUNA),
        ).values(next_check_at=datetime.now(UTC) + timedelta(minutes=2)))


async def deuna_reconciliation_worker() -> None:
    """Concilia intentos abiertos y notificaciones aceptadas de forma durable."""
    while True:
        try:
            for reference in await asyncio.to_thread(_due_deuna_references):
                try:
                    await _reconcile_deuna(reference)
                except Exception:
                    await asyncio.to_thread(_defer_deuna_retry, reference)
                    logger.warning("No se pudo conciliar DEUNA: reference=%s", reference)
        except Exception:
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
