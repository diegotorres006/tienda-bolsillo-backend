"""
ampliacion_radio_job.py — Abre el radio de los pedidos que siguen sin ofertas.

Vivía dentro del job nocturno, que corre una vez por madrugada. Ahí el
descubrimiento progresivo era imposible: por más que el parámetro dijera
"cada 5 minutos", un pedido se ampliaba como mucho una vez por noche.

Corre cada minuto y deja que el parámetro decida el escalón real; el
intervalo de acá solo fija la resolución con que se lo puede respetar.
"""

import asyncio
import logging

from tdservice.app.core.database import SessionLocal
from tdservice.app.services.request_service import RequestService

logger = logging.getLogger("tdservice.descubrimiento")
logger.setLevel(logging.INFO)

_INTERVALO_SEGUNDOS = 60


def _ampliar() -> int:
    db = SessionLocal()
    try:
        return RequestService().ampliar_radio_sin_ofertas(db)
    finally:
        db.close()


async def ampliacion_radio_worker() -> None:
    from tdservice.app.core.config import DB_CONFIG

    await asyncio.sleep(12)

    while True:
        try:
            # Fuera del event loop: la ampliación hace consultas sincrónicas y
            # además manda los push de la franja nueva, que son HTTP
            # bloqueante. Corriendo cada minuto en vez de una vez por noche,
            # un tick cargado congelaría todas las peticiones y los WebSocket.
            ampliadas = await asyncio.to_thread(_ampliar)
            if ampliadas:
                logger.info("solicitudes_radio_ampliado count=%s", ampliadas)
        except Exception:
            logger.exception("ampliacion_radio_worker_error")

        espera = DB_CONFIG.jobs_intervalo_segundos_test or _INTERVALO_SEGUNDOS
        await asyncio.sleep(espera)
