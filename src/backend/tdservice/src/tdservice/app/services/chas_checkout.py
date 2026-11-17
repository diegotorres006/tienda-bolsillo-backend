import asyncio
import logging
import os
from datetime import UTC, datetime, timedelta
from urllib.parse import urlsplit
from uuid import UUID

import httpx
from sqlalchemy import and_, or_, select, update
from sqlalchemy.orm import Session

from tdservice.app.core.database import SessionLocal
from tdservice.app.models.PagoChas import PagoChas
from tdservice.app.models.Suscripcion import HistorialPago
from tdservice.app.services.chas_service import ChasError, ChasService
from tdservice.app.services.subscription_notifications import (
    dispatch_post_commit_push,
    queue_payment_confirmed_notification,
    queue_payment_status_notification,
)
from tdservice.app.utils.launch_bonus import confirm_local_payment

logger = logging.getLogger(__name__)
OPEN = ("CREATING", "UNKNOWN", "PENDING")


def chas_client() -> ChasService | None:
    url, username, password, key, secret, point, service = (
        os.getenv("CHAS_" + name, "") for name in
        ("BASE_URL", "USERNAME", "PASSWORD", "API_KEY", "API_SECRET", "SALE_POINT_ID", "SERVICE_ID")
    )
    try:
        parsed = urlsplit(url)
        if (parsed.scheme != "https" or not parsed.hostname or parsed.username is not None
                or parsed.query or parsed.fragment or min(int(point), int(service)) < 1
                or not all((username, password, key, secret))):
            return None
    except ValueError:
        return None
    return ChasService(url, username, password, key, secret, int(point), int(service))


def new_checkouts_enabled() -> bool:
    return os.getenv("CHAS_CHECKOUT_ENABLED") == "1" and bool(os.getenv("CHAS_WEBHOOK_KEY"))


async def refresh_payment(db: Session, reference: UUID, force: bool = False) -> PagoChas:
    # Commit a short claim before network access so browser polling, worker and
    # webhook cannot drive concurrent status requests for the same payment.
    now = datetime.now(UTC)
    conditions = [
        PagoChas.referencia == reference,
        eligible_for_status(),
        PagoChas.order_id.is_not(None),
    ]
    if not force:
        conditions.append(PagoChas.next_check_at <= now)
    claimed = db.execute(update(PagoChas).where(
        *conditions
    ).values(next_check_at=now + timedelta(seconds=15))).rowcount
    db.commit()
    payment = db.get(PagoChas, reference)
    service = chas_client() if claimed else None
    if service is None:
        return payment

    order_id, amount, notified_at = payment.order_id, payment.historial.monto, payment.notified_at
    db.commit()
    try:
        async with asyncio.timeout(20), httpx.AsyncClient(timeout=8, trust_env=False) as client:
            state = await service.status(client, order_id, reference, amount)
    except (ChasError, TimeoutError):
        logger.warning("CHAS status could not be confirmed: reference=%s", reference)
        return db.get(PagoChas, reference)

    payment = db.execute(select(PagoChas).where(
        PagoChas.referencia == reference,
    ).with_for_update().execution_options(populate_existing=True)).scalar_one()
    notif_payload = None
    if (
        payment.estado == "PENDING" and state != "PENDING"
        or payment.estado == "APPROVED" and state == "REFUNDED"
    ):
        # Use the same lock order as Deuna before changing the subscription.
        history = db.execute(select(HistorialPago).where(
            HistorialPago.id == payment.historial_id,
        ).with_for_update()).scalar_one()
        if state == "APPROVED":
            confirm_local_payment(db, history.id, history.suscripcion.proveedor_id)
            notif_payload = queue_payment_confirmed_notification(db, history.id)
        else:
            history.estado_pago = state
            if state == "REFUNDED":
                logger.warning("CHAS refund needs subscription review: reference=%s", reference)
            if state in ("REJECTED", "REFUNDED"):
                notif_payload = queue_payment_status_notification(db, history.id, state)
        payment.estado = state
        payment.qr_base64 = None
    if state != "PENDING" and payment.notified_at == notified_at:
        payment.notified_at = None
    if payment.expires_at and payment.expires_at <= now:
        payment.qr_base64 = None
    if payment.estado == "PENDING" and payment.expires_at and payment.expires_at + timedelta(hours=1) <= now:
        payment.next_check_at = now + timedelta(minutes=15)
    db.commit()
    dispatch_post_commit_push(notif_payload)
    return payment


def eligible_for_status():
    return or_(PagoChas.estado == "PENDING", and_(PagoChas.estado == "APPROVED", PagoChas.notified_at.is_not(None)))


async def chas_reconciliation_worker() -> None:
    while True:
        if chas_client() is not None:
            with SessionLocal() as db:
                try:
                    now = datetime.now(UTC)
                    stale = select(PagoChas.historial_id).where(
                        PagoChas.estado == "CREATING", PagoChas.next_check_at <= now,
                    )
                    db.execute(update(HistorialPago).where(
                        HistorialPago.id.in_(stale),
                    ).values(estado_pago="UNKNOWN"))
                    db.execute(update(PagoChas).where(
                        PagoChas.estado == "CREATING", PagoChas.next_check_at <= now,
                    ).values(estado="UNKNOWN"))
                    pending = db.scalars(select(PagoChas.referencia).where(
                        PagoChas.order_id.is_not(None), PagoChas.next_check_at <= now,
                        eligible_for_status(),
                    ).order_by(PagoChas.next_check_at).limit(20)).all()
                    db.commit()
                    for reference in pending:
                        try:
                            await refresh_payment(db, reference)
                        except Exception:
                            db.rollback()
                            logger.exception("CHAS reconciliation failed: reference=%s", reference)
                except Exception:
                    db.rollback()
                    logger.exception("CHAS reconciliation batch failed")
        await asyncio.sleep(15)
