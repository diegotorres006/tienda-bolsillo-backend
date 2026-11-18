import asyncio
import hashlib
import logging
from datetime import UTC, datetime, timedelta
from fastapi import HTTPException
from sqlalchemy import select
from sqlalchemy.orm import Session
from tdservice.app.core.database import SessionLocal
from tdservice.app.models.BusinessEmailOutbox import BusinessEmailOutbox as Notice

logger = logging.getLogger(__name__)

_SOLICITUD_EXPECTED = {
    'request_received': 'PENDIENTE',
    'corrections_received': 'PENDIENTE',
    'observed': 'PENDIENTE',
    'rejected': 'RECHAZADO',
    'approved': 'APROBADO',
    'update_approved': 'APROBADO',
}
_RENEWAL_THRESHOLDS = {
    'renewal_10_days': 10,
    'renewal_5_days': 5,
    'renewal_1_day': 1,
}
_PAYMENT_EVENTS = {'payment_confirmed', 'payment_pending'}


def enqueue_business_email(db: Session, user_id: int, recipient: str, event: str,
                           request_id: int | None = None, *, revision: str = 'initial', details=(),
                           payment_id: int | None = None, subscription_id: int | None = None):
    from tdservice.app.services.business_registration_email import _MESSAGES
    if event not in _MESSAGES:
        raise ValueError('Evento de correo desconocido')
    from sqlalchemy import text
    from tdservice.app.models.Usuario import Usuario
    from tdservice.app.models.SolicitudActualizacion import SolicitudActualizacionIdentidad
    from tdservice.app.models.Suscripcion import HistorialPago, SuscripcionNegocio
    enabled = {'account_created', *_SOLICITUD_EXPECTED, *_PAYMENT_EVENTS, *_RENEWAL_THRESHOLDS}
    if event not in enabled:
        raise ValueError('Este evento todavía no tiene reglas de envío habilitadas')
    db.flush()
    user=db.get(Usuario,user_id)
    if user is None or user.email.strip().lower()!=recipient.strip().lower():
        raise ValueError('El destinatario no corresponde a la cuenta del evento')
    scope = None
    if event=='account_created':
        if not user.email_verified:
            raise ValueError('El correo de la cuenta todavía no está verificado')
    elif event in _PAYMENT_EVENTS:
        if request_id is not None or payment_id is None:
            raise ValueError('El pago confirmado no corresponde al aviso')
        payment = db.execute(
            select(HistorialPago).where(HistorialPago.id == payment_id).execution_options(populate_existing=True)
        ).scalar_one_or_none()
        sub = (
            db.execute(
                select(SuscripcionNegocio).where(SuscripcionNegocio.id == payment.suscripcion_id).execution_options(populate_existing=True)
            ).scalar_one_or_none()
            if payment is not None
            else None
        )
        if (
            payment is None
            or sub is None
            or sub.proveedor is None
            or sub.proveedor.usuario_id != user_id
        ):
            raise ValueError('El pago no corresponde a la cuenta del evento')
        if event == 'payment_confirmed' and payment.estado_pago != 'APPROVED':
            raise ValueError('El pago todavía no está confirmado en el servidor')
        if event == 'payment_pending' and payment.estado_pago not in ('PENDING', 'PENDIENTE_REVISION'):
            raise ValueError('El pago no está en revisión pendiente')
        scope = f'payment:{payment_id}'
    elif event in _RENEWAL_THRESHOLDS:
        if request_id is not None or subscription_id is None:
            raise ValueError('La suscripción no corresponde al aviso')
        threshold = _RENEWAL_THRESHOLDS[event]
        sub = db.execute(
            select(SuscripcionNegocio).where(SuscripcionNegocio.id == subscription_id).execution_options(populate_existing=True)
        ).scalar_one_or_none()
        if (
            sub is None
            or sub.proveedor is None
            or sub.proveedor.usuario_id != user_id
            or sub.local is None
            or sub.local.estado.value != 'ACTIVO'
            or sub.estado.value not in ('ACTIVA', 'PERIODO_GRACIA', 'PENDIENTE_PAGO')
            or sub.fecha_vencimiento is None
        ):
            raise ValueError('La suscripción no corresponde al aviso de renovación')
        claimed = db.execute(
            text(
                'SELECT 1 FROM avisos_suscripcion '
                'WHERE suscripcion_id = :sid AND fecha_vencimiento = :exp AND umbral = :umbral'
            ),
            {'sid': subscription_id, 'exp': sub.fecha_vencimiento, 'umbral': threshold},
        ).first()
        if claimed is None:
            raise ValueError('El aviso de renovación no está confirmado para este vencimiento')
        scope = f'sub:{subscription_id}:exp:{sub.fecha_vencimiento.isoformat()}:umbral:{threshold}'
    else:
        request=db.get(SolicitudActualizacionIdentidad,request_id) if request_id is not None else None
        if request is None or request.proveedor is None or request.proveedor.usuario_id!=user_id:
            raise ValueError('La solicitud no corresponde a la cuenta del evento')
        expected=_SOLICITUD_EXPECTED[event]
        if request.estado.value!=expected or (event=='approved' and not request.es_registro_inicial):
            raise ValueError('El estado confirmado no corresponde al aviso')
        if event in ('observed','corrections_received'):
            review=db.execute(text('SELECT crm_estado FROM crm_solicitud_seguimiento WHERE solicitud_id=:sid'),{'sid':request_id}).scalar()
            if review!=('OBSERVADA' if event=='observed' else 'CORREGIDA'):
                raise ValueError('La revisión no confirma el evento del aviso')
    raw_key = f'{user_id}:{event}:{scope}:{revision}' if scope is not None else f'{user_id}:{event}:{request_id}:{revision}'
    key = hashlib.sha256(raw_key.encode()).hexdigest()
    # The unique constraint also handles concurrent requests in separate workers.
    if db.bind.dialect.name == 'postgresql':
        from sqlalchemy.dialects.postgresql import insert
    else:
        from sqlalchemy.dialects.sqlite import insert
    db.execute(insert(Notice).values(
        event_key=key, usuario_id=user_id, recipient=recipient, event=event,
        solicitud_id=request_id, revision=revision, details=list(details),
    ).on_conflict_do_nothing(index_elements=['event_key']))
    return db.scalar(select(Notice).where(Notice.event_key == key))

def _attempt(notice, outcome, *, actor=None, reason=None):
    notice.attempts = [*notice.attempts, {
        'at': datetime.now(UTC).isoformat(), 'outcome': outcome,
        **({'actor_id': actor} if actor is not None else {}),
        **({'reason': reason} if reason else {}),
    }]
    notice.updated_at = datetime.now(UTC)

def dispatch_business_emails(limit=20):
    from tdservice.app.services.business_registration_email import send_business_registration_email
    from tdservice.app.services.email_service import EmailService, DurableEmailError
    from tdservice.app.services.email_notice_links import notice_reference
    now = datetime.now(UTC)
    with SessionLocal() as db:
        stale = db.scalars(select(Notice).where(Notice.status == 'sending',
            Notice.updated_at < now-timedelta(minutes=5)).with_for_update(skip_locked=True)).all()
        for notice in stale:
            notice.status = 'uncertain'
            _attempt(notice, 'worker_interrupted')
        db.commit()
    for _ in range(limit):
        with SessionLocal() as db:
            notice = db.scalar(select(Notice).where(Notice.status == 'pending',
                Notice.next_attempt_at <= datetime.now(UTC)).order_by(Notice.id)
                .with_for_update(skip_locked=True).limit(1))
            if notice is None:
                return
            notice.status = 'sending'
            _attempt(notice, 'started')
            db.commit()
            if notice.revision == 'subscription-reminder':
                from tdservice.app.services.subscription_email_reminders import validate_subscription_reminder
                if not validate_subscription_reminder(db, notice):
                    notice.status = 'failed'
                    _attempt(notice, 'obsolete', reason='subscription_or_deadline_changed')
                    db.commit()
                    continue
            sender = EmailService()
            sender.durable_delivery = True
            try:
                sent = send_business_registration_email(notice.recipient, notice.event,
                    notice.solicitud_id, details=tuple(map(tuple, notice.details)), _sender=sender,
                    _notice_reference=notice_reference(notice))
                notice.status = 'sent' if sent else 'failed'
                notice.provider_id = getattr(sender, 'last_provider_id', None)
                _attempt(notice, notice.status)
            except DurableEmailError as exc:
                _attempt(notice, exc.outcome, reason=exc.reason)
                safe_retries = sum(a['outcome'] == 'safe_retry' for a in notice.attempts)
                notice.status = 'pending' if exc.outcome == 'safe_retry' and safe_retries < 3 else (
                    'failed' if exc.outcome == 'safe_retry' else exc.outcome)
                notice.next_attempt_at = datetime.now(UTC)+timedelta(seconds=30*max(1,safe_retries))
            except Exception:
                # An unclassified transport error may occur after acceptance.
                notice.status = 'uncertain'
                _attempt(notice, 'unclassified_error')
                logger.warning('Resultado de correo incierto (aviso=%s)', notice.id)
            db.commit()

def retry_business_email(db, notice_id, actor_id, *, reason, confirmed_not_delivered=False):
    notice = db.scalar(select(Notice).where(Notice.id == notice_id).with_for_update())
    if notice is None:
        raise HTTPException(404, 'Aviso no encontrado')
    if notice.status == 'uncertain' and not confirmed_not_delivered:
        raise HTTPException(409, 'Confirma primero en SMTP2GO que el correo no fue aceptado.')
    if notice.status not in ('failed','uncertain'):
        raise HTTPException(409, 'Este aviso no admite reenvío.')
    notice.status = 'pending'
    notice.next_attempt_at = datetime.now(UTC)
    _attempt(notice, 'manual_retry', actor=actor_id, reason=reason)
    db.commit()

async def business_email_worker():
    while True:
        try:
            await asyncio.to_thread(dispatch_business_emails)
        except Exception:
            logger.warning('No se pudo procesar la cola de correos; se reintentará el ciclo.')
        await asyncio.sleep(15)
