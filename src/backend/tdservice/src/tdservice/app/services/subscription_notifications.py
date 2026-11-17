import logging
from datetime import datetime
from typing import Any

from sqlalchemy import inspect, select
from sqlalchemy.orm import Session

from tdservice.app.core.database import SessionLocal
from tdservice.app.models.Notificacion import Notificacion, TipoNotificacion
from tdservice.app.models.Proveedor import LocalProveedor, Proveedor
from tdservice.app.models.Suscripcion import HistorialPago, Plan, SuscripcionNegocio
from tdservice.app.models.Usuario import Usuario
from tdservice.app.services.business_email_outbox import enqueue_business_email
from tdservice.app.utils.mensajes_fcm import NotificationTypeEnum, parse_message

logger = logging.getLogger(__name__)

_RENEWAL_EVENT_BY_THRESHOLD = {
    10: "renewal_10_days",
    5: "renewal_5_days",
    1: "renewal_1_day",
}


def schema_supports_full_notifications(db: Session) -> bool:
    """Comprueba si la BD contiene outbox y columnas completas de notificaciones.

    En PostgreSQL con migraciones aplicadas siempre devuelve True; solo evita
    fallar en fixtures antiguos de esquema mínimo sin `business_email_outbox`.
    """
    inspector = inspect(db.connection())
    if not inspector.has_table("business_email_outbox") or not inspector.has_table("notificaciones"):
        return False
    notif_cols = {col["name"] for col in inspector.get_columns("notificaciones")}
    if not {"data", "target_route"}.issubset(notif_cols):
        return False
    user_cols = {col["name"] for col in inspector.get_columns("usuarios")}
    return "email" in user_cols


def _format_date(dt: datetime | None) -> str:
    return dt.strftime("%d/%m/%Y") if dt is not None else "Vigente"


def _resolve_payment_reference(db: Session, payment: HistorialPago) -> str:
    inspector = inspect(db.connection())
    if inspector.has_table("pagos_chas"):
        from tdservice.app.models.PagoChas import PagoChas

        chas_row = db.query(PagoChas.referencia).filter(PagoChas.historial_id == payment.id).first()
        if chas_row is not None and chas_row[0] is not None:
            return f"CHAS-{chas_row[0]}"
    return payment.transaccion_id_deuna or f"PAY-{payment.id}"


def _build_in_app_and_push_payload(
    db: Session,
    usuario_id: int,
    notif_type: NotificationTypeEnum,
    template_data: dict[str, Any],
    *,
    insert_row: bool = True,
) -> dict[str, Any]:
    msg = parse_message(notif_type, template_data)
    if insert_row:
        db.add(
            Notificacion(
                usuario_id=usuario_id,
                title=msg["title"],
                body=msg["body"],
                type=notif_type.value,
                data=msg["data"],
                target_route="/subscription",
                is_read=False,
                es_finalizada=False,
            )
        )
        db.flush()
    return {
        "usuario_id": usuario_id,
        "notif_type": notif_type.value,
        "push_message": msg,
    }


def _load_payment_context(db: Session, payment_id: int):
    db.flush()
    payment = db.execute(
        select(HistorialPago).where(HistorialPago.id == payment_id).execution_options(populate_existing=True)
    ).scalar_one_or_none()
    if payment is None:
        return None
    sub = db.execute(
        select(SuscripcionNegocio).where(SuscripcionNegocio.id == payment.suscripcion_id).execution_options(populate_existing=True)
    ).scalar_one_or_none()
    if sub is None:
        return None
    local = db.get(LocalProveedor, sub.local_id)
    proveedor = db.get(Proveedor, sub.proveedor_id)
    if local is None or proveedor is None:
        return None
    usuario = db.get(Usuario, proveedor.usuario_id)
    if usuario is None:
        return None
    plan = db.get(Plan, payment.plan_id or sub.plan_id)
    plan_nombre = plan.nombre if plan is not None else f"Plan {payment.plan_id or sub.plan_id}"
    business_label = proveedor.nombre_comercial or proveedor.razon_social or f"Proveedor {proveedor.id}"
    local_label = local.nombre_local or f"Local {local.id}"
    ref_label = _resolve_payment_reference(db, payment)
    return payment, sub, local, proveedor, usuario, plan_nombre, business_label, local_label, ref_label


def queue_payment_confirmed_notification(db: Session, payment_id: int) -> dict[str, Any] | None:
    """Encola correo durable `payment_confirmed` y crea notificación in-app/push."""
    if not schema_supports_full_notifications(db):
        return None
    ctx = _load_payment_context(db, payment_id)
    if ctx is None:
        return None
    payment, sub, local, _prov, usuario, plan_nombre, business_label, local_label, ref_label = ctx
    expiration_str = _format_date(payment.fecha_fin_cobertura or sub.fecha_vencimiento)
    details = [
        ("Negocio", business_label),
        ("Local", local_label),
        ("Plan", plan_nombre),
        ("Referencia", ref_label),
        ("Monto", f"USD {payment.monto:.2f}"),
        ("Vigencia hasta", expiration_str),
    ]
    if payment.bono_dias and payment.bono_dias > 0:
        details.append(("Bono aplicado", f"{payment.bono_dias} días adicionales"))

    if usuario.email and usuario.email.strip():
        enqueue_business_email(
            db,
            usuario.id,
            usuario.email.strip(),
            "payment_confirmed",
            payment_id=payment.id,
            details=tuple(details),
        )

    return _build_in_app_and_push_payload(
        db,
        usuario.id,
        NotificationTypeEnum.SUBSCRIPTION_PAYMENT_CONFIRMED,
        {
            "local_nombre": local_label,
            "plan_nombre": plan_nombre,
            "fecha_fin": expiration_str,
            "payment_id": payment.id,
            "local_id": local.id,
        },
    )


def queue_payment_pending_notification(db: Session, payment_id: int) -> dict[str, Any] | None:
    """Encola correo durable `payment_pending` cuando el pago entra a revisión."""
    if not schema_supports_full_notifications(db):
        return None
    ctx = _load_payment_context(db, payment_id)
    if ctx is None:
        return None
    payment, _sub, _local, _prov, usuario, plan_nombre, business_label, local_label, ref_label = ctx
    if usuario.email and usuario.email.strip():
        enqueue_business_email(
            db,
            usuario.id,
            usuario.email.strip(),
            "payment_pending",
            payment_id=payment.id,
            details=(
                ("Negocio", business_label),
                ("Local", local_label),
                ("Plan", plan_nombre),
                ("Referencia", ref_label),
                ("Monto", f"USD {payment.monto:.2f}"),
            ),
        )
    return None


def queue_payment_status_notification(
    db: Session,
    payment_id: int,
    status: str,
    *,
    reason: str | None = None,
) -> dict[str, Any] | None:
    """Registra notificación in-app y payload push para rechazo o reverso de pago."""
    if not schema_supports_full_notifications(db):
        return None
    ctx = _load_payment_context(db, payment_id)
    if ctx is None:
        return None
    payment, _sub, local, _prov, usuario, _plan_nombre, _biz, local_label, _ref = ctx
    normalized = (status or "").upper()
    if normalized in ("REFUNDED", "REVERSED"):
        return _build_in_app_and_push_payload(
            db,
            usuario.id,
            NotificationTypeEnum.SUBSCRIPTION_PAYMENT_REFUNDED,
            {
                "local_nombre": local_label,
                "payment_id": payment.id,
                "local_id": local.id,
            },
        )
    if normalized == "REJECTED":
        detail = f"Local {local_label}: {reason.strip()}" if reason and reason.strip() else (
            f"El pago del local {local_label} no fue aprobado. Revisa tus opciones en Suscripciones."
        )
        return _build_in_app_and_push_payload(
            db,
            usuario.id,
            NotificationTypeEnum.SUBSCRIPTION_PAYMENT_REJECTED,
            {
                "detalle": detail,
                "payment_id": payment.id,
                "local_id": local.id,
            },
        )
    return None


def queue_subscription_reminder_channels(
    db: Session,
    *,
    subscription_id: int,
    usuario_id: int,
    local_id: int,
    local_nombre: str | None,
    expiration: datetime,
    days: int,
    threshold: int,
    message: str,
    created_at: datetime | None = None,
) -> dict[str, Any]:
    """Crea la notificación enriquecida y encola el correo de renovación si aplica."""
    local_label = local_nombre or str(local_id)
    notif = Notificacion(
        usuario_id=usuario_id,
        title="Vencimiento de tu suscripción",
        body=f"Local {local_label}: {message}",
        type=TipoNotificacion.SUBSCRIPTION_EXPIRATION_REMINDER.value,
        data={
            "type": TipoNotificacion.SUBSCRIPTION_EXPIRATION_REMINDER.value,
            "subscription_id": subscription_id,
            "local_id": local_id,
            "umbral": threshold,
            "screen": "SubscriptionScreen",
            "target_route": "/subscription",
        },
        target_route="/subscription",
        is_read=False,
        es_finalizada=False,
        **({"created_at": created_at} if created_at is not None else {}),
    )
    db.add(notif)
    db.flush()

    event = _RENEWAL_EVENT_BY_THRESHOLD.get(threshold)
    if event is not None:
        sub = db.execute(
            select(SuscripcionNegocio).where(SuscripcionNegocio.id == subscription_id).execution_options(populate_existing=True)
        ).scalar_one_or_none()
        usuario = db.get(Usuario, usuario_id)
        if sub is not None and usuario is not None and usuario.email and usuario.email.strip():
            plan = db.get(Plan, sub.plan_id)
            proveedor = db.get(Proveedor, sub.proveedor_id)
            plan_nombre = plan.nombre if plan is not None else f"Plan {sub.plan_id}"
            business_label = (
                (proveedor.nombre_comercial or proveedor.razon_social or f"Proveedor {proveedor.id}")
                if proveedor is not None
                else local_label
            )
            unit = "día" if days == 1 else "días"
            enqueue_business_email(
                db,
                usuario.id,
                usuario.email.strip(),
                event,
                subscription_id=subscription_id,
                details=(
                    ("Negocio", business_label),
                    ("Local", local_label),
                    ("Plan", plan_nombre),
                    ("Tiempo restante", f"{days} {unit}"),
                    ("Vence", _format_date(expiration)),
                ),
            )

    return _build_in_app_and_push_payload(
        db,
        usuario_id,
        NotificationTypeEnum.SUBSCRIPTION_EXPIRATION_REMINDER,
        {
            "local_nombre": local_label,
            "detalle": message,
            "subscription_id": subscription_id,
            "local_id": local_id,
            "umbral": threshold,
        },
        insert_row=False,
    )


def dispatch_post_commit_push(payloads: dict[str, Any] | list[dict[str, Any]] | None) -> None:
    """Emite WebSocket `notificacion_nueva` y push FCM tras el commit sin lanzar errores."""
    if not payloads:
        return
    items = [payloads] if isinstance(payloads, dict) else list(payloads)
    if not items:
        return

    from tdservice.app.services.notification_fcm_service import NotificationService
    from tdservice.app.services.realtime_service import RealtimeService

    realtime = RealtimeService()
    fcm = NotificationService()
    db: Session = SessionLocal()
    try:
        for item in items:
            uid = item["usuario_id"]
            try:
                realtime.notificacion_nueva(uid, item["notif_type"])
            except Exception:
                logger.warning("subscription_notifications realtime error usuario_id=%s", uid)
            try:
                fcm.send_to_user(db, uid, item["push_message"])
            except Exception:
                logger.warning("subscription_notifications fcm error usuario_id=%s", uid)
    finally:
        db.close()
