import asyncio
import logging

from tdservice.app.core.database import SessionLocal
from tdservice.app.services.subscription_notifications import dispatch_post_commit_push
from tdservice.app.utils.subscription_alerts import process_subscription_reminders
from tdservice.app.utils.subscription_schema import subscription_schema_ready

logger = logging.getLogger("tdservice.subscription_reminders")


def _process_reminders():
    with SessionLocal() as db, db.begin():
        if not subscription_schema_ready(db):
            logger.warning("Recordatorios pausados: faltan requisitos de las migraciones 122/126")
            return 0
        count, push_payloads = process_subscription_reminders(db)
        from tdservice.app.services.subscription_email_reminders import create_subscription_email_reminders
        email_reminders = create_subscription_email_reminders(db)
    dispatch_post_commit_push(push_payloads)
    return count + email_reminders


async def subscription_reminders_worker():
    await asyncio.sleep(12)
    while True:
        try:
            await asyncio.to_thread(_process_reminders)
        except Exception:
            logger.exception("subscription_reminders_worker_error")
        await asyncio.sleep(3600)
