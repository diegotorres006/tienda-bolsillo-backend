"""
expired_chats_job.py — Job nocturno para expirar chats post-aceptación.

Ejecuta una vez por madrugada (hora configurable en config.json → jobs_hora_madrugada).
Bloquea conversaciones activas cuya oferta fue aceptada hace más días del umbral configurado
(config.json → chat_post_aceptacion_dias).
"""

import asyncio
import logging
from datetime import UTC, datetime

from tdservice.app.core.database import SessionLocal

logger = logging.getLogger("tdservice.chat_expiration")


def _segundos_hasta_madrugada(hora: int) -> float:
    """
    Calcula los segundos que faltan para la próxima ocurrencia de `hora`:00 UTC.
    Si ya pasó la hora de hoy, apunta al mismo horario de mañana.
    """
    ahora = datetime.now(UTC)
    proxima = ahora.replace(hour=hora, minute=0, second=0, microsecond=0)
    if proxima <= ahora:
        from datetime import timedelta
        proxima += timedelta(days=1)
    return (proxima - ahora).total_seconds()


async def expired_accepted_chats_worker() -> None:
    """
    Worker en background que bloquea chats post-aceptación expirados una vez por madrugada.
    """
    from tdservice.app.core.config import DB_CONFIG
    from tdservice.app.services.chat_service import ChatService

    # Pequeño delay de arranque para que la app esté completamente iniciada
    await asyncio.sleep(15)

    chat_service = ChatService()

    while True:
        if DB_CONFIG.jobs_intervalo_segundos_test is not None:
            espera = DB_CONFIG.jobs_intervalo_segundos_test
            logger.info("expired_chats_worker_TEST intervalo=%ss", espera)
        else:
            hora = DB_CONFIG.jobs_hora_madrugada
            espera = _segundos_hasta_madrugada(hora)
            logger.info(
                "expired_chats_worker_sleeping segundos=%.0f proxima_ejecucion_hora_utc=%s",
                espera, hora,
            )
        await asyncio.sleep(espera)

        db = SessionLocal()
        try:
            blocked = chat_service.bloquear_expirados_post_aceptacion(db)
            if blocked:
                logger.info("chats_post_aceptacion_bloqueados count=%s", blocked)
        except Exception:
            logger.exception("expired_accepted_chats_worker_error")
        finally:
            db.close()
