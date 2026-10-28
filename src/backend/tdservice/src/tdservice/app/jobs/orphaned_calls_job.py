"""
orphaned_calls_job.py — Red de seguridad para llamadas "colgadas".

A diferencia del resto de jobs (que corren una vez por madrugada), este
corre cada ORPHANED_CALLS_SWEEP_INTERVAL_SECONDS: una llamada huérfana
bloquea a cliente y proveedor para volver a llamarse entre sí mientras
siga en un estado activo (ver ESTADOS_ACTIVOS en llamada_service.py), así
que la detección debe ser rápida y no esperar al ciclo nocturno.
"""

import asyncio
import logging

from tdservice.app.core.database import SessionLocal
from tdservice.app.services.llamada_service import LlamadaService

logger = logging.getLogger("tdservice.orphaned_calls")
logger.setLevel(logging.INFO)

ORPHANED_CALLS_SWEEP_INTERVAL_SECONDS = 300  # 5 minutos


async def orphaned_calls_sweep_worker() -> None:
    """Worker en background que finaliza llamadas huérfanas periódicamente."""
    await asyncio.sleep(30)  # dejar que la app termine de arrancar

    service = LlamadaService()

    while True:
        db = SessionLocal()
        try:
            swept = await service.sweep_orphaned_calls(db)
            if swept:
                logger.warning("llamadas_huerfanas_finalizadas count=%s", swept)
        except Exception:
            logger.exception("orphaned_calls_sweep_worker_error")
        finally:
            db.close()

        await asyncio.sleep(ORPHANED_CALLS_SWEEP_INTERVAL_SECONDS)
