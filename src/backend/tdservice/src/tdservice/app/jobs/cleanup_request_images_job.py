"""
cleanup_request_images_job.py — Job nocturno que libera las fotos de los
pedidos que ya no llevan a ninguna parte.

Ejecuta una vez por madrugada (hora configurable en config.json →
jobs_hora_madrugada). Borra las fotos de los pedidos CANCELADA y EXPIRADA con
más de `imagenes_dias_retencion` días de cerrados, y las de sus ofertas.

La ventana es un parámetro de sistema y no una constante: cuánto tiempo se
conserva la foto de un pedido muerto es una decisión de negocio que puede
cambiar sin desplegar. A diferencia del peso y el formato de la imagen, este
número no tiene espejo en el cliente, así que la DB puede gobernarlo sola.
"""

import asyncio
import logging
from datetime import UTC, datetime, timedelta

from tdservice.app.core.database import SessionLocal
from tdservice.app.repository.parametro_sistema_repository import get_valor
from tdservice.app.services.image_retention_service import ImageRetentionService

logger = logging.getLogger("tdservice.cleanup_request_images")
logger.setLevel(logging.INFO)

DIAS_RETENCION_DEFECTO = 90


def _log(msg: str) -> None:
    ahora = datetime.now(UTC)
    fecha = ahora.strftime("%d/%m/%y")
    hora = ahora.strftime("%H:%M")
    logger.info("[JOBS][%s][%s] CLEANUP_IMAGES %s", fecha, hora, msg)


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


async def cleanup_request_images_worker() -> None:
    """
    Worker en background que purga fotos de pedidos muertos una vez por
    madrugada.
    """
    from tdservice.app.core.config import DB_CONFIG

    _log("STARTED")
    # Delay escalonado para no solapar con los otros workers al arrancar.
    await asyncio.sleep(25)

    while True:
        db = SessionLocal()
        try:
            dias = int(
                get_valor(db, "imagenes_dias_retencion", DIAS_RETENCION_DEFECTO)
            )
            pedido, oferta = ImageRetentionService(
            ).purgar_imagenes_de_pedidos_muertos(db, dias)
            _log(
                f"DELETED pedidos={pedido} ofertas={oferta} retencion={dias}d"
            )
        except Exception as exc:
            _log(f"ERROR {exc}")
            logger.exception("cleanup_request_images_worker_error")
        finally:
            db.close()

        hora = DB_CONFIG.jobs_hora_madrugada
        espera = _segundos_hasta_madrugada(hora)
        _log(f"SLEEPING proxima_ejecucion_hora_utc={hora}")
        await asyncio.sleep(espera)
