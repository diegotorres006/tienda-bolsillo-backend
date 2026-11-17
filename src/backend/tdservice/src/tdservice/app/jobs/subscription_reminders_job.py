import asyncio
import logging

from tdservice.app.core.database import SessionLocal
from tdservice.app.utils.subscription_alerts import create_subscription_reminders

logger = logging.getLogger("tdservice.subscription_reminders")


def _process_reminders():
    with SessionLocal() as db, db.begin():
        from tdservice.app.services.subscription_email_reminders import create_subscription_email_reminders
        internal = create_subscription_reminders(db)
        return internal + create_subscription_email_reminders(db)


async def subscription_reminders_worker():
    await asyncio.sleep(12)
    while True:
        try:
            await asyncio.to_thread(_process_reminders)
        except Exception:
            logger.exception("subscription_reminders_worker_error")
        await asyncio.sleep(3600)
