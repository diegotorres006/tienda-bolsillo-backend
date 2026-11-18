import uuid
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.permissions import AccionCLAD
from tdservice.app.core.security import (
    get_current_user,
    get_provider,
    require_permission,
)
from tdservice.app.models import Usuario
from tdservice.app.models.Proveedor import LocalProveedor
from tdservice.app.models.PagoChas import PagoChas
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

def _local_for_user(db, current_user, proveedor, local_id=None):
    try:
        return resolve_subscription_local(db, proveedor.id, local_id, current_user.local_operado_id)
    except PermissionError as exc:
        raise HTTPException(status_code=403, detail=str(exc)) from exc


@router.post("/checkout", response_model=CheckoutResponse)
async def checkout(request: CheckoutRequest, current_user: Usuario = Depends(get_current_user), db: Session = Depends(get_db)) -> Any:
    proveedor = get_provider(db, current_user)
    local_id = _local_for_user(db, current_user, proveedor, request.local_id)
    plan = db.query(Plan).filter(Plan.id == request.plan_id).first()
    if not plan or not plan.is_active or not plan.duracion_dias or plan.duracion_dias<=0:
        raise HTTPException(status_code=400, detail="Plan no disponible para compra")
    record_local_activation(db, local_id, proveedor.id)
    suscripcion = db.query(SuscripcionNegocio).filter(SuscripcionNegocio.local_id == local_id).first()
    if suscripcion is None:
        raise HTTPException(status_code=409, detail="El local no tiene suscripción; revisar catálogo y migraciones")
    total = subscription_total(plan.precio)
    internal_ref = f"SUB-{local_id}-{uuid.uuid4().hex[:8].upper()}"
    try:
        payment_response = await DeunaService().request_payment(amount=float(total), detail=f"Suscripción local {local_id}: {plan.nombre}", transaction_ref=internal_ref)
    except Exception as exc:
        db.rollback()
        raise HTTPException(status_code=502, detail="Error de comunicación con pasarela de pagos") from exc
    db.add(HistorialPago(suscripcion_id=suscripcion.id, plan_id=plan.id,
        duracion_dias=plan.duracion_dias, transaccion_id_deuna=internal_ref,
        monto=total, deeplink=payment_response.get("deeplink")))
    db.commit()
    return CheckoutResponse(local_id=local_id, transaction_id=internal_ref, deeplink=payment_response.get("deeplink", ""))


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
    historial = (
        db.query(HistorialPago)
        .filter(HistorialPago.transaccion_id_deuna == request.transaction_ref)
        .with_for_update()
        .first()
    )

    if not historial:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Transacción no encontrada en el sistema")

    # No dejar que un proveedor consulte/dispare la verificacion del pago de otro.
    if historial.suscripcion.local.proveedor_id != proveedor.id or (current_user.local_operado_id is not None and historial.suscripcion.local_id != current_user.local_operado_id):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Acceso denegado")

    # Idempotencia: sin este corte, cada llamada a /verify sobre un pago que
    # ya se había aprobado (reintento del cliente, doble tap, timeout que
    # reintenta tras recibir la respuesta pero antes de procesarla) volvía a
    # entrar al bloque de abajo y sumaba otros plan.duracion_dias a
    # fecha_vencimiento -- regalando suscripción gratis por cada verify
    # repetido de un mismo pago ya cobrado una sola vez.
    if historial.estado_pago == "APPROVED":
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
        raise HTTPException(status_code=status.HTTP_500_INTERNAL_SERVER_ERROR, detail="Error verificando el pago con Deuna")
        
    estado_deuna = verification.get("status")
    
    if estado_deuna == "APPROVED":
        try:
            result = confirm_local_payment(db, historial.id, proveedor.id)
            notif_payload = queue_payment_confirmed_notification(db, historial.id)
        except PermissionError as exc:
            db.rollback()
            raise HTTPException(status_code=403, detail=str(exc)) from exc
        except ValueError as exc:
            db.rollback()
            raise HTTPException(status_code=409, detail=str(exc)) from exc
        db.commit()
        dispatch_post_commit_push(notif_payload)
        return VerifyPaymentResponse(status="APPROVED", mensaje="Pago exitoso, suscripción del local activada.", suscripcion_activada=True, **result)
    else:
        previous_status = historial.estado_pago
        next_status = estado_deuna or "REJECTED"
        historial.estado_pago = next_status
        notif_payload = None
        if next_status in ("REJECTED", "REVERSED", "REFUNDED") and previous_status != next_status:
            notif_payload = queue_payment_status_notification(db, historial.id, next_status)
        db.commit()
        dispatch_post_commit_push(notif_payload)

        return VerifyPaymentResponse(
            status=estado_deuna or "UNKNOWN",
            mensaje=f"El pago se encuentra en estado: {estado_deuna}",
            suscripcion_activada=False
        )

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
        db.query(HistorialPago, PagoChas.referencia, PagoTarjeta.referencia)
        .outerjoin(PagoChas, PagoChas.historial_id == HistorialPago.id)
        .outerjoin(PagoTarjeta, PagoTarjeta.historial_id == HistorialPago.id)
        .order_by(HistorialPago.created_at.desc())
        .all()
    )
    resultado = []
    for h, chas_reference, card_reference in historial:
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
            monto=h.monto,
            estado_pago=h.estado_pago,
            fecha_creacion=h.created_at
        ))
    return resultado
