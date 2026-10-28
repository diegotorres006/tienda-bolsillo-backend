"""
Handlers de eventos de notificación: implementan
"Evento de dominio → Event Handler → Notification Service → FCM" sin que
los casos de uso de negocio dependan directo de Firebase/WebSocket.

RealtimeEventHandler y PushNotificationEventHandler (TICKET-8) se
suscriben al mismo UserNotificationEvent, en ese orden (ver
register_event_handlers en core/events.py). El EventBus los despacha de
forma síncrona y secuencial dentro del mismo publish(), sin ningún
`await` entre medio -- por eso el chequeo de conexión que hace
PushNotificationEventHandler ve exactamente el mismo estado que dejó
RealtimeEventHandler un instante antes, sin necesidad de que se pasen
información entre sí.

PedidoActualizadoEventHandler y NotificationDispatchEventHandler
(TICKET-9) son más simples: reconstruyen, literalmente, la llamada
directa a RealtimeService/NotificationService que antes hacían
entrega_service.py y transaccion_service.py. La deduplicación WS/push
para estos dos no depende del orden de suscripción -- vive dentro de
NotificationService.send_to_user(s), que ya filtra a quien tenga
WebSocket vivo antes de mandar FCM.
"""

import logging

from tdservice.app.core.database import SessionLocal
from tdservice.app.core.events import (
    NotificationDispatchEvent,
    PedidoActualizadoEvent,
    UserNotificationEvent,
)

logger = logging.getLogger(__name__)


class RealtimeEventHandler:
    """
    Intenta entregar el evento por WebSocket a cada destinatario que
    tenga una conexión viva en este momento. Fire-and-forget (mismo
    mecanismo que ya usa RealtimeService.pedido_actualizado): no espera
    confirmación de entrega, así que nunca bloquea al publisher síncrono.

    Si `ws_type` viene vacío, no hay contenido realtime propio que mandar
    -- típico de publishers cuyo aviso "en vivo" ya lo cubre otro canal
    (p. ej. NotificacionService.save() ya dispara notificacion_nueva por
    su cuenta). En ese caso no hace nada: evita un WS duplicado.
    """

    def handle(self, event: UserNotificationEvent) -> None:
        if not event.ws_type:
            return

        from tdservice.app.services.chat_service import _schedule_notify, manager

        payload = {"type": event.ws_type, **event.ws_payload}
        for usuario_id in event.usuario_ids:
            if not manager.has_connection(usuario_id):
                continue
            try:
                _schedule_notify(manager.send_to_user(usuario_id, payload))
            except Exception:
                logger.warning(
                    "RealtimeEventHandler: no se pudo empujar '%s' al usuario %s",
                    event.ws_type, usuario_id, exc_info=True,
                )


class PushNotificationEventHandler:
    """
    Manda FCM solo a los destinatarios que NO tengan una conexión
    WebSocket viva en este momento -- a quien sí la tiene ya lo alcanzó
    (o lo está por alcanzar) RealtimeEventHandler, suscrito antes que
    este handler para el mismo evento.
    """

    def handle(self, event: UserNotificationEvent) -> None:
        from tdservice.app.services.chat_service import manager
        from tdservice.app.services.notification_fcm_service import (
            NotificationService,
        )

        destinatarios = [
            usuario_id
            for usuario_id in event.usuario_ids
            if not manager.has_connection(usuario_id)
        ]
        if not destinatarios:
            return

        db = SessionLocal()
        try:
            NotificationService().send_to_users(
                db,
                destinatarios,
                {
                    "title": event.push_title,
                    "body": event.push_body,
                    "data": event.push_data,
                },
            )
        except Exception:
            logger.warning(
                "PushNotificationEventHandler: fallo al enviar '%s' a %s",
                event.ws_type, destinatarios, exc_info=True,
            )
        finally:
            db.close()


class PedidoActualizadoEventHandler:
    """Reconstruye la llamada a RealtimeService.pedido_actualizado que
    antes hacían entrega_service.py/transaccion_service.py directo."""

    def handle(self, event: PedidoActualizadoEvent) -> None:
        from tdservice.app.services.realtime_service import RealtimeService

        realtime = RealtimeService()
        if event.usuario_ids is not None:
            usuario_ids = list(event.usuario_ids)
        else:
            usuario_ids = realtime.usuarios_de_ids(
                event.db, event.cliente_id, event.proveedor_id
            )
        realtime.pedido_actualizado(
            usuario_ids,
            event.evento,
            solicitud_id=event.solicitud_id,
            oferta_id=event.oferta_id,
            estado_oferta=event.estado_oferta,
        )


class NotificationDispatchEventHandler:
    """Reconstruye la llamada al método `*_notify` de NotificationService
    que antes hacían entrega_service.py/transaccion_service.py directo."""

    def handle(self, event: NotificationDispatchEvent) -> None:
        from tdservice.app.services.notification_fcm_service import (
            NotificationService,
        )

        notify_fn = getattr(NotificationService(), event.method)
        if event.schedule_as_background_task:
            if event.background_tasks is None:
                logger.warning(
                    "NotificationDispatchEvent '%s' descartada: background_tasks es None",
                    event.method,
                )
                return
            event.background_tasks.add_task(notify_fn, *event.args)
        elif event.needs_background_tasks:
            if event.background_tasks is None:
                logger.warning(
                    "NotificationDispatchEvent '%s' descartada: background_tasks es None",
                    event.method,
                )
                return
            notify_fn(event.background_tasks, *event.args)
        else:
            notify_fn(*event.args)
