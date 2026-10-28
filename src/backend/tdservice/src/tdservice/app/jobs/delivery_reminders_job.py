import asyncio
import logging

from tdservice.app.core.database import SessionLocal
from tdservice.app.services.delivery_reminder_service import DeliveryReminderService

logger = logging.getLogger("tdservice.delivery_reminders")
logger.setLevel(logging.INFO)


async def delivery_reminders_worker() -> None:
    """
    Worker en background que procesa recordatorios logísticos para cliente/proveedor.

    Frecuencias y ventanas se configuran por variables de entorno.
    """
    await asyncio.sleep(8)

    service = DeliveryReminderService()

    while True:
        config = service.get_runtime_config()
        db = SessionLocal()
        try:
            summary = service.process_due_reminders(db=db, config=config)
            total_sent = summary["client_sent"] + summary["provider_sent"]
            if total_sent > 0:
                logger.info(
                    "delivery_reminders_sent client=%s provider=%s candidates_client=%s candidates_provider=%s",
                    summary["client_sent"],
                    summary["provider_sent"],
                    summary["client_candidates"],
                    summary["provider_candidates"],
                )
        except Exception:
            logger.exception("delivery_reminders_worker_error")
        finally:
            db.close()

        await asyncio.sleep(config.worker_interval_seconds)
