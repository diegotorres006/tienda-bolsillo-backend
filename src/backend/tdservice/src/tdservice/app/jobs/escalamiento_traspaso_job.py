"""
escalamiento_traspaso_job.py — Auto-escala traspasos de Solicitud sin ack.

Fase 4 / HU-2c: la ventana de confirmación de un traspaso es de 10 minutos,
así que -- igual que expired_reservations_job.py -- este job corre cada
pocos minutos, no una vez por madrugada.
"""

import asyncio
import logging

from tdservice.app.core.database import SessionLocal
from tdservice.app.services.traspaso_service import TraspasoService

logger = logging.getLogger("tdservice.traspasos")
logger.setLevel(logging.INFO)

_INTERVALO_SEGUNDOS = 60


async def escalamiento_traspaso_worker() -> None:
    from tdservice.app.core.config import DB_CONFIG

    await asyncio.sleep(15)

    while True:
        db = SessionLocal()
        try:
            procesados = TraspasoService().escalar_o_cancelar_vencidos(db)
            if procesados:
                logger.info("traspasos_vencidos_procesados count=%s", procesados)
        except Exception:
            logger.exception("escalamiento_traspaso_worker_error")
        finally:
            db.close()

        espera = DB_CONFIG.jobs_intervalo_segundos_test or _INTERVALO_SEGUNDOS
        await asyncio.sleep(espera)
