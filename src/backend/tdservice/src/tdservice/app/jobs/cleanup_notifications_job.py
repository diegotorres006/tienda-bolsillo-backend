"""
cleanup_notifications_job.py — Job nocturno para eliminar notificaciones antiguas.

Ejecuta una vez por madrugada (hora configurable en config.json → jobs_hora_madrugada).
Borra notificaciones con más de `notificaciones_dias_retencion` días de antigüedad (default 14).
"""

import asyncio
import logging
from datetime import UTC, datetime, timedelta

from tdservice.app.core.database import SessionLocal
from tdservice.app.services.notificacion_service import NotificacionService

logger = logging.getLogger("tdservice.cleanup_notifications")
logger.setLevel(logging.INFO)


def _log(msg: str) -> None:
    ahora = datetime.now(UTC)
    fecha = ahora.strftime("%d/%m/%y")
    hora = ahora.strftime("%H:%M")
    logger.info("[JOBS][%s][%s] CLEANUP %s", fecha, hora, msg)


def _segundos_hasta_madrugada(hora: int) -> float:
    """
    Calcula los segundos que faltan para la próxima ocurrencia de `hora`:00 UTC.
    Si ya pasó la hora de hoy, apunta al mismo horario de mañana.
    """
    ahora = datetime.now(UTC)
    proxima = ahora.replace(hour=hora, minute=0, second=0, microsecond=0)
    if proxima <= ahora:
        proxima += timedelta(days=1)
    return (proxima - ahora).total_seconds()


async def cleanup_notifications_worker() -> None:
    """
    Worker en background que elimina notificaciones antiguas una vez por madrugada.
    """
    from tdservice.app.core.config import DB_CONFIG

    _log("STARTED")
    # Delay escalonado para no solapar con otros workers al arrancar
    await asyncio.sleep(20)

    while True:
        dias = DB_CONFIG.notificaciones_dias_retencion
        seg_test = DB_CONFIG.notificaciones_segundos_retencion_test
        db = SessionLocal()
        try:
            deleted = NotificacionService().delete_old(db, dias=dias, segundos_test=seg_test)
            label = f"{seg_test}s" if seg_test is not None else f"{dias}d"
            _log(f"DELETED count={deleted} retencion={label}")
        except Exception as exc:
            _log(f"ERROR {exc}")
            logger.exception("cleanup_notifications_worker_error")
        finally:
            db.close()

        if DB_CONFIG.notificaciones_cleanup_intervalo_segundos_test is not None:
            espera = DB_CONFIG.notificaciones_cleanup_intervalo_segundos_test
            _log(f"TEST next_run_in={espera}s")
        else:
            hora = DB_CONFIG.jobs_hora_madrugada
            espera = _segundos_hasta_madrugada(hora)
            _log(f"SLEEPING proxima_ejecucion_hora_utc={hora}")
        await asyncio.sleep(espera)
