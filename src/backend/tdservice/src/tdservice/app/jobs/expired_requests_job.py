"""
expired_requests_job.py — Job nocturno para cerrar solicitudes expiradas.

Ejecuta una vez por madrugada (hora configurable en config.json �� jobs_hora_madrugada).
Cierra solicitudes cuya fecha_expiracion ha pasado y bloquea sus chats asociados.
"""

import asyncio
import logging
from datetime import UTC, datetime

from tdservice.app.core.database import SessionLocal
from tdservice.app.services.request_service import RequestService

logger = logging.getLogger("tdservice.expiration")
logger.setLevel(logging.INFO)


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


async def expired_requests_worker() -> None:
    """
    Worker en background que cierra solicitudes expiradas una vez por madrugada.
    """
    from tdservice.app.core.config import DB_CONFIG

    # Pequeño delay para asegurar que la app haya arrancado completamente
    await asyncio.sleep(5)

    while True:
        if DB_CONFIG.jobs_intervalo_segundos_test is not None:
            espera = DB_CONFIG.jobs_intervalo_segundos_test
            logger.info("expired_requests_worker_TEST intervalo=%ss", espera)
        else:
            hora = DB_CONFIG.jobs_hora_madrugada
            espera = _segundos_hasta_madrugada(hora)
            logger.info(
                "expired_requests_worker_sleeping segundos=%.0f proxima_ejecucion_hora_utc=%s",
                espera, hora,
            )
        await asyncio.sleep(espera)

        db = SessionLocal()
        try:
            service = RequestService()
            # La ampliación de radio se mudó a ampliacion_radio_job: con
            # escalones de minutos no puede depender de un job nocturno.
            closed = service.close_expired_requests(db)
            if closed:
                logger.info("solicitudes_expiradas_cerradas count=%s", closed)
        except Exception:
            logger.exception("Error al cerrar solicitudes expiradas")
        finally:
            db.close()
