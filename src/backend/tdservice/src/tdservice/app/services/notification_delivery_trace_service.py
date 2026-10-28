"""
Instrumentación TEMPORAL de diagnóstico de delay de notificaciones push
(ver investigación de delay de notificaciones, sección "8. Diagnóstico
basado en timestamps").

Registra, por (mensaje, dispositivo), los timestamps de cada tramo del
pipeline backend -> FCM -> dispositivo -> banner. El lado backend se llena
en NotificationService.send_to_users (`record_batch_sent`); el cliente
Flutter completa el resto vía PATCH /fcm/delivery-trace (`record_client_report`),
correlacionado por fcm_message_id.

No es parte del dominio del producto -- este archivo y la tabla que llena
se pueden eliminar una vez confirmada la causa raíz del delay.
"""

import logging
from datetime import datetime

from sqlalchemy.orm import Session

from tdservice.app.models.CuentaDispositivo import CuentaDispositivo
from tdservice.app.models.NotificacionDeliveryTrace import NotificacionDeliveryTrace

logger = logging.getLogger(__name__)


def record_batch_sent(
    db: Session,
    *,
    asociaciones: list[CuentaDispositivo],
    notif_type: str,
    created_at_backend: datetime,
    sent_to_fcm_at: datetime,
    fcm_response_at: datetime,
    responses: list | None,
    batch_error: str | None = None,
) -> None:
    """Escribe una fila por dispositivo destinatario del batch.

    `responses` es la lista de `messaging.SendResponse` en el mismo orden
    que `asociaciones` (o None si el batch completo falló antes de obtener
    respuesta -- ver except en send_to_users). Nunca debe interrumpir el
    envío real de push: cualquier error acá se loguea y se descarta, sin
    hacer rollback de cambios ajenos a esta tabla porque el caller sigue
    usando la misma sesión `db` después de esta llamada.
    """
    try:
        for idx, asociacion in enumerate(asociaciones):
            resp = responses[idx] if responses is not None else None
            db.add(
                NotificacionDeliveryTrace(
                    fcm_message_id=getattr(resp, "message_id", None),
                    usuario_id=asociacion.usuario_id,
                    device_id=asociacion.device_id,
                    notif_type=notif_type,
                    created_at_backend=created_at_backend,
                    sent_to_fcm_at=sent_to_fcm_at,
                    fcm_response_at=fcm_response_at,
                    fcm_success=resp.success if resp is not None else False,
                    fcm_error=str(resp.exception)
                    if resp is not None and not resp.success
                    else batch_error,
                )
            )
        db.commit()
    except Exception:
        db.rollback()
        logger.warning(
            "record_batch_sent: fallo al registrar traza de diagnóstico",
            exc_info=True,
        )


def record_client_report(
    db: Session,
    *,
    fcm_message_id: str,
    received_by_flutter_at: datetime | None,
    local_notification_show_called_at: datetime | None,
    app_state: str | None,
    battery_optimization_exempt: bool | None,
    client_os_version: str | None,
) -> bool:
    """Completa la fila que el backend ya escribió al enviar, con lo que
    reporta el cliente. Devuelve False si no hay fila para ese
    fcm_message_id (mensaje viejo ya purgado, o id desconocido)."""
    trace = (
        db.query(NotificacionDeliveryTrace)
        .filter(NotificacionDeliveryTrace.fcm_message_id == fcm_message_id)
        .order_by(NotificacionDeliveryTrace.id.desc())
        .first()
    )
    if trace is None:
        return False

    trace.received_by_flutter_at = received_by_flutter_at
    trace.local_notification_show_called_at = local_notification_show_called_at
    trace.app_state = app_state
    trace.battery_optimization_exempt = battery_optimization_exempt
    trace.client_os_version = client_os_version
    trace.client_reported_at = datetime.now()
    db.commit()
    return True
