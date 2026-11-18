import asyncio
import logging

from tdservice.app.core.database import SessionLocal
from tdservice.app.services.subscription_notifications import dispatch_post_commit_push
from tdservice.app.utils.subscription_alerts import process_subscription_reminders

logger = logging.getLogger("tdservice.subscription_reminders")


def _process_reminders():
    with SessionLocal() as db, db.begin():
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
