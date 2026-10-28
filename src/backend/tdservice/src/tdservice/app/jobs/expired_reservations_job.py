"""
expired_reservations_job.py — Libera las reservas cuya ventana de pago venció.

A diferencia de los jobs nocturnos, este corre cada pocos minutos: la ventana
de pago se mide en minutos, así que revisar una vez por madrugada dejaría al
proveedor bloqueado casi un día por una reserva que ya murió.
"""

import asyncio
import logging

from tdservice.app.core.database import SessionLocal
from tdservice.app.services.calificacion_service import CalificacionService
from tdservice.app.services.entrega_service import EntregaService
from tdservice.app.services.request_service import RequestService
from tdservice.app.services.transaccion_service import TransaccionService

logger = logging.getLogger("tdservice.reservas")
logger.setLevel(logging.INFO)

_INTERVALO_SEGUNDOS = 60


async def expired_reservations_worker() -> None:
    from tdservice.app.core.config import DB_CONFIG

    await asyncio.sleep(10)

    while True:
        db = SessionLocal()
        try:
            service = RequestService()

            sin_confirmar = service.expirar_confirmaciones_vencidas(db)
            if sin_confirmar:
                logger.info("confirmaciones_expiradas count=%s", sin_confirmar)

            # Avisar antes de expirar, en la misma pasada: así una reserva que
            # cruza las dos ventanas en el mismo tick recibe primero su aviso.
            avisadas = service.avisar_reservas_por_vencer(db)
            if avisadas:
                logger.info("reservas_por_vencer_avisadas count=%s", avisadas)

            liberadas = service.expirar_reservas_vencidas(db)
            if liberadas:
                logger.info("reservas_expiradas_liberadas count=%s", liberadas)

            entregas = EntregaService()
            cerradas = entregas.cerrar_entregas_vencidas(db)
            if cerradas:
                logger.info("entregas_cerradas_por_ventana count=%s", cerradas)

            # Las declaradas sin código no se cierran solas, pero tampoco
            # pueden quedarse abiertas: pasan a reclamo para soporte.
            escaladas = entregas.escalar_entregas_sin_confirmar(db)
            if escaladas:
                logger.info("entregas_escaladas_a_disputa count=%s", escaladas)
            # El comprobante que nadie revisó: la última espera del ciclo
            # que no tenía reloj.
            TransaccionService().escalar_validaciones_vencidas(db)

            reveladas = CalificacionService().revelar_vencidas(db)
            if reveladas:
                logger.info("calificaciones_reveladas count=%s", reveladas)
        except Exception:
            logger.exception("expired_reservations_worker_error")
        finally:
            db.close()

        espera = DB_CONFIG.jobs_intervalo_segundos_test or _INTERVALO_SEGUNDOS
        await asyncio.sleep(espera)
