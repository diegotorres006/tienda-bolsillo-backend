"""
Endpoints de gestión de tokens FCM (multi-device).

POST /fcm/token                              → registrar dispositivo (máx 5 por usuario)
DELETE /fcm/token                            → desregistrar dispositivo (logout completo)
PATCH /fcm/cuenta-dispositivo/desactivar     → desactivar esta cuenta en el dispositivo (cambio de cuenta sin logout)
POST /fcm/test/{id}                          → ping de prueba (solo desarrollo)
"""

import os
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.security import get_current_user
from tdservice.app.models import Usuario
from tdservice.app.schemas.request.notification_delivery_trace_request import (
    NotificationDeliveryTraceRequest,
)
from tdservice.app.services import notification_delivery_trace_service as trace_service
from tdservice.app.services.fire_cloud_messaging import get_fire_cloud_messaging_service
from tdservice.app.services.interfaces.fire_cloud_messaging import (
    IFireCloudMessagingService,
)
from tdservice.app.services.interfaces.notification_fcm_service import (
    INotificationService,
)
from tdservice.app.services.notification_fcm_service import get_notification_service

router = APIRouter(prefix="/fcm", tags=["fcm"])

_ENTORNOS_DESARROLLO = {"dev", "development", "local", "test"}


def _en_entorno_desarrollo() -> bool:
    """Mismo criterio que core/security.py para distinguir dev de
    producción -- este endpoint de prueba no debe quedar accesible en
    producción (TICKET-13)."""
    environment = os.getenv("ENVIRONMENT") or os.getenv("ENV")
    return environment is not None and environment.lower() in _ENTORNOS_DESARROLLO


@router.post(
    "/token",
    summary="Registrar dispositivo FCM (multi-device, máx 5)",
)
def save_fcm_token(
    *,
    fcm_token: str,
    current_platform: str,
    device_id: UUID | None = None,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    fire_cloud_messaging_service: IFireCloudMessagingService = Depends(get_fire_cloud_messaging_service),
) -> dict:
    """
    Registra el dispositivo actual. Si ya existe el token, actualiza la plataforma.
    Si supera el límite de 5 dispositivos, elimina el más antiguo.

    `device_id` es el identificador de instalación generado por el cliente
    (independiente del token FCM, sobrevive a su rotación). Es opcional
    todavía por compatibilidad con clientes que no lo mandan.
    """
    return fire_cloud_messaging_service.register_device(
        db=db,
        user=current_user,
        fcm_token=fcm_token,
        platform=current_platform,
        device_id=device_id,
    )


@router.delete(
    "/token",
    summary="Desregistrar dispositivo FCM (logout)",
)
def delete_fcm_token(
    *,
    fcm_token: str,
    device_id: UUID | None = None,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    fire_cloud_messaging_service: IFireCloudMessagingService = Depends(get_fire_cloud_messaging_service),
) -> dict:
    """
    Elimina únicamente el token del dispositivo actual.
    No afecta otros dispositivos del mismo usuario.
    """
    return fire_cloud_messaging_service.unregister_device(
        db=db,
        user=current_user,
        fcm_token=fcm_token,
        device_id=device_id,
    )


@router.patch(
    "/cuenta-dispositivo/desactivar",
    summary="Desactivar la cuenta actual en un dispositivo (cambio de cuenta sin logout)",
)
def desactivar_cuenta_dispositivo(
    *,
    device_id: UUID,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    fire_cloud_messaging_service: IFireCloudMessagingService = Depends(get_fire_cloud_messaging_service),
) -> dict:
    """
    Marca esta cuenta como inactiva en el dispositivo indicado: deja de
    recibir push ahí. Pensado para "cambiar de cuenta sin cerrar sesión"
    -- el dispositivo sigue registrado y otras cuentas guardadas en él no
    se ven afectadas. Es la misma desactivación que dispara el logout
    completo (`DELETE /fcm/token`) y `POST /auth/logout`.
    """
    result = fire_cloud_messaging_service.desactivar_cuenta_dispositivo(
        db=db, usuario_id=current_user.id, device_id=device_id,
    )
    db.commit()
    return result


@router.post(
    "/test/{user_id}",
    status_code=status.HTTP_200_OK,
    summary="Ping-Pong Notification (solo desarrollo)",
)
def send_test_notification(
    user_id: int,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
    notification_service: INotificationService = Depends(get_notification_service),
) -> dict:
    if not _en_entorno_desarrollo():
        # 404, no 403: en producción este endpoint no debe ni delatar que
        # existe.
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND)

    if user_id != current_user.id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Solo puedes enviarte una notificación de prueba a ti mismo",
        )

    results = notification_service.send_test_ping(db, user_id)
    if not results:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="El usuario no tiene dispositivos registrados",
        )

    return {"status": "ok", "results": results}


@router.patch(
    "/delivery-trace",
    summary="Reportar timestamps de recepción/renderizado de un push (diagnóstico TEMPORAL)",
)
def report_delivery_trace(
    body: NotificationDeliveryTraceRequest,
    db: Session = Depends(get_db),
) -> dict:
    """
    Instrumentación TEMPORAL para la investigación de delay de
    notificaciones push (ver plan de diagnóstico por timestamps). El
    cliente Flutter llama esto tanto desde el handler de background como
    desde el de foreground apenas procesa un push, para completar la fila
    que el backend ya escribió al enviarlo (ver
    NotificationService.send_to_users / notification_delivery_trace_service).

    Sin autenticación a propósito: el handler de background corre en un
    isolate nuevo sin la sesión del usuario cargada en memoria (ver
    SessionService), y exigir un login ahí metería latencia justo en el
    tramo que se está intentando medir. El único dato que acepta es
    `fcm_message_id`, que solo conoce quien de verdad recibió ese push
    puntual -- no expone ni modifica nada del dominio del producto. Este
    endpoint (y la tabla que llena) se eliminan una vez confirmada la
    causa raíz del delay.
    """
    found = trace_service.record_client_report(
        db,
        fcm_message_id=body.fcm_message_id,
        received_by_flutter_at=body.received_by_flutter_at,
        local_notification_show_called_at=body.local_notification_show_called_at,
        app_state=body.app_state,
        battery_optimization_exempt=body.battery_optimization_exempt,
        client_os_version=body.client_os_version,
    )
    return {"status": "ok" if found else "not_found"}
