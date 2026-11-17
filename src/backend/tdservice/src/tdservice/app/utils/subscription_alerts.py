from datetime import datetime, timedelta
from math import ceil

from sqlalchemy import DateTime, text


def subscription_warning(expiration, is_free: bool, now=None):
    now = now or datetime.now()
    if expiration is None:
        return None, None, None
    days = max(0, ceil((expiration - now).total_seconds() / 86400))
    if days > 10:
        return days, None, None
    period = "Tu bono gratuito" if is_free else "Tu suscripción"
    if days == 0:
        return 0, 0, f"{period} terminó. Contrata un plan para continuar usando el servicio."
    threshold = min(t for t in (10, 5, 3, 2, 1) if days <= t)
    unit = "día" if days == 1 else "días"
    return days, threshold, f"{period} termina en {days} {unit}. Contrata un plan antes del vencimiento para continuar usando el servicio."


def process_subscription_reminders(db, now=None):
    """Genera avisos in-app, correos durables (10/5/1d) y payloads push sin duplicar por umbral."""
    now = now or datetime.now()
    from tdservice.app.services.subscription_notifications import (
        queue_subscription_reminder_channels,
        schema_supports_full_notifications,
    )

    full_notifications = schema_supports_full_notifications(db)
    query = text("""
        SELECT s.id, s.fecha_vencimiento, s.local_id, l.nombre_local, p.tipo, pr.usuario_id
        FROM suscripciones s JOIN planes p ON p.id=s.plan_id
        JOIN locales_proveedor l ON l.id=s.local_id
        JOIN proveedores pr ON pr.id=l.proveedor_id
        JOIN usuarios u ON u.id=pr.usuario_id
        WHERE s.estado IN ('ACTIVA','PERIODO_GRACIA','PENDIENTE_PAGO')
          AND s.fecha_vencimiento IS NOT NULL AND s.fecha_vencimiento <= :until
          AND l.estado='ACTIVO' AND pr.estado <> 'INACTIVO' AND u.estado IN ('ACTIVO','PENDIENTE')
        ORDER BY s.id
    """).columns(fecha_vencimiento=DateTime())
    rows = db.execute(query, {"until": now + timedelta(days=10)}).mappings().all()
    count = 0
    push_payloads = []
    for row in rows:
        days, threshold, message = subscription_warning(row['fecha_vencimiento'], row['tipo']=='FREEMIUM', now)
        if threshold is None:
            continue
        claim = db.execute(text("""
            INSERT INTO avisos_suscripcion (suscripcion_id, fecha_vencimiento, umbral)
            VALUES (:id, :expiration, :threshold)
            ON CONFLICT (suscripcion_id, fecha_vencimiento, umbral) DO NOTHING
            RETURNING suscripcion_id
        """), {'id':row['id'], 'expiration':row['fecha_vencimiento'], 'threshold':threshold})
        if claim.scalar_one_or_none() is None:
            continue
        if full_notifications:
            push_payloads.append(
                queue_subscription_reminder_channels(
                    db,
                    subscription_id=row['id'],
                    usuario_id=row['usuario_id'],
                    local_id=row['local_id'],
                    local_nombre=row['nombre_local'],
                    expiration=row['fecha_vencimiento'],
                    days=days,
                    threshold=threshold,
                    message=message,
                    created_at=now,
                )
            )
        else:
            db.execute(text("""
                INSERT INTO notificaciones (usuario_id, title, body, type, is_read, es_finalizada, created_at)
                VALUES (:user_id, :title, :message, 'GENERAL', false, false, :now)
            """), {'user_id':row['usuario_id'], 'title':'Vencimiento de tu suscripción', 'message':f"Local {row['nombre_local'] or row['local_id']}: {message}", 'now':now})
        count += 1
    return count, push_payloads


def create_subscription_reminders(db, now=None):
    """Guarda avisos in-app y encola correos de renovación; devuelve la cantidad creada."""
    count, _ = process_subscription_reminders(db, now)
    return count
