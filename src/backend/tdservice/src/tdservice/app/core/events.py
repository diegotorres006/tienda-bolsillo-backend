"""
Event bus in-process para desacoplar los casos de uso de la
infraestructura de notificaciones (WS/FCM).

Los servicios de negocio publican un DomainEvent (`event_bus.publish(...)`)
en vez de llamar directo a NotificationService/RealtimeService -- esa
llamada vive en handlers, suscritos una sola vez al arrancar la app (ver
`register_event_handlers`, invocado desde el lifespan de api.py). Los
handlers concretos llegan en un ticket aparte; esto es solo la
infraestructura del bus.
"""

import logging
from collections import defaultdict
from collections.abc import Callable
from dataclasses import dataclass

from fastapi import BackgroundTasks
from sqlalchemy.orm import Session

logger = logging.getLogger(__name__)


@dataclass(frozen=True)
class DomainEvent:
    """Clase base de todos los eventos de dominio publicados en el bus."""


@dataclass(frozen=True)
class UserNotificationEvent(DomainEvent):
    """
    Evento genérico: avisar a un conjunto de usuarios, con el payload ya
    armado para cada canal. Los eventos de negocio concretos (entrega
    actualizada, pedido nuevo, etc.) publican una instancia de este mismo
    tipo -- lo que cambia entre ellos es el contenido, no el mecanismo de
    entrega: RealtimeEventHandler intenta WebSocket primero; a quien no
    tenga una conexión viva en ese momento, PushNotificationEventHandler
    le manda FCM (ver app/services/notification_event_handlers.py).
    """

    usuario_ids: tuple[int, ...]
    ws_type: str
    ws_payload: dict
    push_title: str
    push_body: str
    push_data: dict


@dataclass(frozen=True)
class PedidoActualizadoEvent(DomainEvent):
    """
    Reemplaza una llamada directa a RealtimeService.pedido_actualizado
    desde entrega_service.py/transaccion_service.py (TICKET-9). Lleva
    `db` -- la misma sesión ya abierta del caller -- porque el handler
    corre síncrono dentro del mismo request, no en una cola diferida.
    """

    db: Session
    cliente_id: int | None
    proveedor_id: int | None
    evento: str
    solicitud_id: int | None = None
    oferta_id: int | None = None
    estado_oferta: str | None = None
    # Override: cuando los destinatarios no son "los dos lados de una
    # transacción/oferta" sino una lista arbitraria (p. ej. proveedores
    # en un radio geográfico), se manda acá y el handler la usa directo
    # en vez de resolverla por cliente_id/proveedor_id.
    usuario_ids: tuple[int, ...] | None = None


@dataclass(frozen=True)
class NotificationDispatchEvent(DomainEvent):
    """
    Reemplaza una llamada directa a un método `*_notify` de
    NotificationService (TICKET-9). `method` es el nombre público del
    método; `args` son los argumentos posicionales que recibía la llamada
    directa, sin `background_tasks` -- no todos los métodos lo usan (ver
    `needs_background_tasks`), así que va aparte.

    El propio NotificationService.send_to_user(s) ya filtra a quien tenga
    WebSocket vivo en este momento (ver TICKET-8/9), así que este evento
    no necesita coordinarse con PedidoActualizadoEvent para deduplicar.
    """

    method: str
    args: tuple = ()
    needs_background_tasks: bool = True
    background_tasks: BackgroundTasks | None = None
    # Algunos *_notify no reciben background_tasks porque hacen su propio
    # diferido interno (background_tasks.add_task(self._task_xxx, ...)) --
    # esos usan needs_background_tasks=False. Unos pocos son al revés: el
    # método en sí es síncrono sin diferido propio, y es el CALLER quien
    # históricamente lo agenda con background_tasks.add_task(notify_fn,
    # ...) para no bloquear la respuesta. schedule_as_background_task
    # preserva ese comportamiento.
    schedule_as_background_task: bool = False


EventHandler = Callable[[DomainEvent], None]


class EventBus:
    """
    Registro de handlers por tipo de evento exacto (no por jerarquía) y
    despacho síncrono, in-process. No persiste eventos ni garantiza
    entrega -- la base de datos sigue siendo la fuente de verdad de los
    datos y estados de negocio; un handler que necesite hacer I/O externo
    (FCM, etc.) debe usar BackgroundTasks por su cuenta, igual que hace
    hoy NotificationService.
    """

    def __init__(self) -> None:
        self._handlers: dict[type[DomainEvent], list[EventHandler]] = defaultdict(
            list
        )

    def subscribe(self, event_type: type[DomainEvent], handler: EventHandler) -> None:
        self._handlers[event_type].append(handler)

    def publish(self, event: DomainEvent) -> None:
        """Nunca propaga la excepción de un handler: un fallo al notificar
        no debe tumbar la operación de negocio que publicó el evento."""
        handlers = self._handlers.get(type(event), [])
        if not handlers:
            logger.debug("event_bus: sin handlers para %s", type(event).__name__)
            return
        for handler in handlers:
            try:
                handler(event)
            except Exception:
                logger.exception(
                    "event_bus: handler %s falló para evento %s",
                    getattr(handler, "__name__", repr(handler)),
                    type(event).__name__,
                )


event_bus = EventBus()


def get_event_bus() -> EventBus:
    return event_bus


def register_event_handlers() -> None:
    """
    Punto único de suscripción de handlers: cada handler nuevo se
    registra acá, no en el módulo donde vive su clase. Se llama una sola
    vez, desde el lifespan de api.py, antes de que la app reciba tráfico.

    Import diferido (no a nivel de módulo) para evitar el ciclo
    core.events -> notification_event_handlers -> core.events.
    """
    from tdservice.app.services.notification_event_handlers import (
        NotificationDispatchEventHandler,
        PedidoActualizadoEventHandler,
        PushNotificationEventHandler,
        RealtimeEventHandler,
    )

    # Orden importa: RealtimeEventHandler debe correr primero para que,
    # cuando le toque a PushNotificationEventHandler, el estado de
    # conexiones que observa ya sea el definitivo para este publish().
    event_bus.subscribe(UserNotificationEvent, RealtimeEventHandler().handle)
    event_bus.subscribe(UserNotificationEvent, PushNotificationEventHandler().handle)
    event_bus.subscribe(PedidoActualizadoEvent, PedidoActualizadoEventHandler().handle)
    event_bus.subscribe(
        NotificationDispatchEvent, NotificationDispatchEventHandler().handle
    )
