import hashlib
from datetime import datetime, timedelta
from zoneinfo import ZoneInfo

from sqlalchemy import DateTime, text
from tdservice.app.models.BusinessEmailOutbox import BusinessEmailOutbox as Notice

BUSINESS_TIMEZONE = ZoneInfo("America/Guayaquil")
THRESHOLDS = (10, 7, 3, 1)


def business_now(now=None):
    now = now or datetime.now(BUSINESS_TIMEZONE)
    # Legacy subscription timestamps are stored as Ecuador local wall time.
    return now.astimezone(BUSINESS_TIMEZONE).replace(tzinfo=None) if now.tzinfo else now


def _subscriptions(db, subscription_id=None, *, lock=False, now=None):
    sql = """
        SELECT s.id, s.local_id, s.fecha_vencimiento, s.estado, p.tipo,
               l.nombre_local, pr.nombre_comercial, pr.usuario_id, u.email
        FROM suscripciones s JOIN planes p ON p.id=s.plan_id
        JOIN locales_proveedor l ON l.id=s.local_id AND l.proveedor_id=s.proveedor_id
        JOIN proveedores pr ON pr.id=s.proveedor_id JOIN usuarios u ON u.id=pr.usuario_id
        WHERE s.estado IN ('ACTIVA','PERIODO_GRACIA','PENDIENTE_PAGO')
          AND s.fecha_vencimiento IS NOT NULL
          AND l.estado='ACTIVO' AND pr.estado='ACTIVO' AND u.estado='ACTIVO'
          AND u.email_verified=true
    """
    parameters = {'id':subscription_id}
    if now is not None:
        sql += ' AND s.fecha_vencimiento>:now AND s.fecha_vencimiento<:until'
        parameters.update(now=now,until=(now+timedelta(days=11)).replace(hour=0,minute=0,second=0,microsecond=0))
    if subscription_id is not None:
        sql += " AND s.id=:id"
    if lock and db.bind.dialect.name == 'postgresql':
        sql += " FOR UPDATE OF s,l,pr,u"
    return db.execute(text(sql).columns(fecha_vencimiento=DateTime()), parameters).mappings().all()


def _period(row):
    return 'trial' if row['tipo']=='FREEMIUM' or row['estado']=='PERIODO_GRACIA' else 'paid'


def _details(row, period):
    return [
        ['Negocio', row['nombre_comercial'] or 'Mi Negocio'],
        ['Local', row['nombre_local'] or str(row['local_id'])],
        ['Período', 'Prueba' if period=='trial' else 'Suscripción pagada'],
        ['Vencimiento', row['fecha_vencimiento'].strftime('%d/%m/%Y %H:%M')+' (America/Guayaquil)'],
    ]


def create_subscription_email_reminders(db, now=None):
    now = business_now(now)
    if db.bind.dialect.name == 'postgresql':
        from sqlalchemy.dialects.postgresql import insert
    else:
        from sqlalchemy.dialects.sqlite import insert
    count = 0
    for row in _subscriptions(db, lock=True, now=now):
        days = (row['fecha_vencimiento'].date()-now.date()).days
        if days not in THRESHOLDS or row['fecha_vencimiento'] <= now:
            continue
        period = _period(row)
        key = hashlib.sha256(f"subscription:{row['id']}:{row['local_id']}:{row['fecha_vencimiento'].isoformat()}:{days}".encode()).hexdigest()
        result = db.execute(insert(Notice).values(
            event_key=key, usuario_id=row['usuario_id'], recipient=row['email'],
            event=f"{'trial' if period=='trial' else 'renewal'}_{days}_{'day' if days==1 else 'days'}",
            revision='subscription-reminder', suscripcion_id=row['id'], local_id=row['local_id'],
            fecha_vencimiento=row['fecha_vencimiento'], umbral=days, periodo=period,
            details=_details(row, period),
        ).on_conflict_do_nothing().returning(Notice.id))
        count += int(result.scalar_one_or_none() is not None)
    return count


def validate_subscription_reminder(db, notice, now=None):
    """Keep subscription/recipient rows locked until the delivery transaction ends."""
    if notice.suscripcion_id is None:
        return False
    now = business_now(now)
    rows = _subscriptions(db, notice.suscripcion_id, lock=True)
    if not rows:
        return False
    row = rows[0]
    valid = (row['local_id']==notice.local_id and row['usuario_id']==notice.usuario_id
        and row['email'].strip().lower()==notice.recipient.strip().lower()
        and row['fecha_vencimiento']==notice.fecha_vencimiento
        and _period(row)==notice.periodo
        and (row['fecha_vencimiento'].date()-now.date()).days==notice.umbral
        and notice.umbral in THRESHOLDS and row['fecha_vencimiento']>now)
    if valid:
        notice.details = _details(row, notice.periodo)
    return valid
