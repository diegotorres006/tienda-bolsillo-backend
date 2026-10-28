from datetime import datetime

from pydantic import BaseModel


class NotificationDeliveryTraceRequest(BaseModel):
    """DTO del reporte que manda el cliente Flutter al recibir un push
    (ver PATCH /fcm/delivery-trace). Instrumentación TEMPORAL de
    diagnóstico -- correlaciona con la fila que el backend ya escribió al
    enviar, vía `fcm_message_id` (mismo valor que RemoteMessage.messageId).
    """

    fcm_message_id: str
    received_by_flutter_at: datetime
    local_notification_show_called_at: datetime | None = None
    app_state: str | None = None
    battery_optimization_exempt: bool | None = None
    client_os_version: str | None = None
