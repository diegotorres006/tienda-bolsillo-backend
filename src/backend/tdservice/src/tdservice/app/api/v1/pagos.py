import uuid
from datetime import datetime, timedelta
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.permissions import AccionCLAD
from tdservice.app.core.security import (
    get_current_user,
    get_provider,
    require_permission,
)
from tdservice.app.models import Usuario
from tdservice.app.models.enums import EstadoSuscripcionEnum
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
from tdservice.app.utils.subscription_billing import subscription_total

router = APIRouter(prefix="/pagos", tags=["Pagos (Deuna)"])

@router.post("/checkout", response_model=CheckoutResponse)
async def checkout(
    request: CheckoutRequest,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> Any:
    # 1. El proveedor se deriva del JWT, nunca del body -- evita que un
    # proveedor inicie/pise el pago de otro pasando un proveedor_id ajeno.
    proveedor = get_provider(db, current_user)

    # 2. Validar que el plan existe y es comprable (FREEMIUM no tiene
    # duracion_dias -- no se compra, se asigna automaticamente en el signup).
    plan = db.query(Plan).filter(Plan.id == request.plan_id).first()
    if not plan:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Plan no encontrado")
    if plan.duracion_dias is None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"El plan '{plan.nombre}' no está disponible para compra",
        )


    total = subscription_total(plan.precio)

    # 3. Preparar la llamada a Deuna
    deuna_service = DeunaService()
    internal_ref = f"SUB-{proveedor.id}-{uuid.uuid4().hex[:8].upper()}"
    
    try:
        # Llamamos al API de Deuna para generar el link de pago
        payment_response = await deuna_service.request_payment(
            amount=float(total),
            detail=f"Suscripcion a Plan {plan.nombre}",
            transaction_ref=internal_ref
        )
    except Exception:
        raise HTTPException(status_code=status.HTTP_500_INTERNAL_SERVER_ERROR, detail="Error de comunicación con pasarela de pagos")
        
    # 4. Guardar un registro pendiente en la base de datos (Suscripcion temporal y Pago pendiente)
    # Todo proveedor ya tiene una suscripcion freemium desde el signup, asi
    # que este flujo casi siempre actualiza una existente en vez de crear
    # una nueva -- por eso plan_id y estado se reasignan siempre, no solo
    # cuando `suscripcion` es None (si no, comprar/actualizar de plan no
    # tendria ningun efecto).
    suscripcion = db.query(SuscripcionNegocio).filter(SuscripcionNegocio.proveedor_id == proveedor.id).first()

    if not suscripcion:
        suscripcion = SuscripcionNegocio(proveedor_id=proveedor.id, plan_id=plan.id)
        db.add(suscripcion)
    else:
        suscripcion.plan_id = plan.id

    suscripcion.estado = EstadoSuscripcionEnum.PENDIENTE_PAGO
    db.commit()
    db.refresh(suscripcion)

    historial = HistorialPago(
        suscripcion_id=suscripcion.id,
        transaccion_id_deuna=internal_ref,
        monto=total,
        deeplink=payment_response.get("deeplink")
    )
    db.add(historial)
    db.commit()
    
    return CheckoutResponse(
        transaction_id=internal_ref, # Devolvemos nuestra referencia interna para que el frontend pueda hacer el verify
        deeplink=payment_response.get("deeplink", "")
    )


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
    if historial.suscripcion.proveedor_id != proveedor.id:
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
            mensaje="Pago ya verificado. Plan activo.",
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
        # 3. Actualizar el pago y activar la suscripción
        historial.estado_pago = "APPROVED"
        
        suscripcion = historial.suscripcion
        if suscripcion.plan is None or suscripcion.plan.duracion_dias is None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="La suscripción no tiene un plan comprable asociado",
            )

        # Si aun no vencia, se extiende desde fecha_vencimiento (no se
        # pierden dias ya pagados al renovar antes de que expire); si ya
        # vencio o es la primera activacion, se cuenta desde ahora. La
        # duracion depende del plan comprado (30/180/365 dias).
        ahora = datetime.now()
        base = (
            suscripcion.fecha_vencimiento
            if suscripcion.fecha_vencimiento and suscripcion.fecha_vencimiento > ahora
            else ahora
        )
        suscripcion.fecha_vencimiento = base + timedelta(days=suscripcion.plan.duracion_dias)
        suscripcion.estado = EstadoSuscripcionEnum.ACTIVA

        db.commit()
        return VerifyPaymentResponse(
            status="APPROVED",
            mensaje="Pago exitoso, plan activado.",
            suscripcion_activada=True
        )
    else:
        historial.estado_pago = estado_deuna or "REJECTED"
        db.commit()
        
        return VerifyPaymentResponse(
            status=estado_deuna or "UNKNOWN",
            mensaje=f"El pago se encuentra en estado: {estado_deuna}",
            suscripcion_activada=False
        )

@router.get("/mi-suscripcion", response_model=MiSuscripcionResponse)
async def mi_suscripcion(
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> Any:
    """
    Estado de suscripcion del proveedor autenticado, para que la app decida
    si muestra el banner de renovacion (a 10/5/2 dias de vencer) o el aviso
    de bloqueo. Se calcula al vuelo en cada llamada -- no hay scheduler que
    empuje esto de forma proactiva, asi que la app debe consultarlo al abrir
    la pantalla principal del proveedor.
    """
    proveedor = get_provider(db, current_user)
    suscripcion = proveedor.suscripcion
    if not suscripcion:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="El proveedor no tiene suscripcion registrada",
        )

    return MiSuscripcionResponse(
        plan_nombre=suscripcion.plan.nombre if suscripcion.plan else f"Plan {suscripcion.plan_id}",
        estado=suscripcion.estado_efectivo,
        fecha_vencimiento=suscripcion.fecha_vencimiento,
        dias_restantes=suscripcion.dias_restantes,
        aviso_umbral=suscripcion.aviso_umbral,
    )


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
    historial = db.query(HistorialPago).order_by(HistorialPago.created_at.desc()).all()
    resultado = []
    for h in historial:
        proveedor_nombre = "Desconocido"
        if h.suscripcion and h.suscripcion.proveedor:
            proveedor_nombre = h.suscripcion.proveedor.nombre_comercial or f"Proveedor {h.suscripcion.proveedor.id}"
        
        resultado.append(AdminHistorialItem(
            transaccion_id=h.transaccion_id_deuna or "Desconocido",
            proveedor_nombre=proveedor_nombre,
            monto=h.monto,
            estado_pago=h.estado_pago,
            fecha_creacion=h.created_at
        ))
    return resultado
