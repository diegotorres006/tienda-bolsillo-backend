"""
Unit tests de RealtimeEventHandler / PushNotificationEventHandler
(TICKET-8). Sustituye el ChatConnectionManager real y NotificationService
por dobles de prueba -- no abre sockets ni toca FCM/DB de verdad.

Correr con: python -m unittest tests.test_notification_event_handlers
"""

import unittest
from unittest.mock import patch

from tdservice.app.core.events import EventBus, UserNotificationEvent
from tdservice.app.services.notification_event_handlers import (
    PushNotificationEventHandler,
    RealtimeEventHandler,
)


class _FakeManager:
    """Doble de chat_service.manager: sin sockets reales."""

    def __init__(self, connected_ids):
        self._connected = set(connected_ids)

    def has_connection(self, usuario_id):
        return usuario_id in self._connected

    def send_to_user(self, usuario_id, payload):
        # _schedule_notify se mockea en todos los tests: alcanza con un
        # valor cualquiera, no hace falta un coroutine real.
        return None


def _event(usuario_ids):
    return UserNotificationEvent(
        usuario_ids=tuple(usuario_ids),
        ws_type="pedido_actualizado",
        ws_payload={"evento": "test"},
        push_title="Título",
        push_body="Cuerpo",
        push_data={"type": "TEST"},
    )


def _event_sin_ws(usuario_ids):
    """Como los que publica notification_fcm_service._publicar_push
    (TICKET-9): sin contenido realtime propio."""
    return UserNotificationEvent(
        usuario_ids=tuple(usuario_ids),
        ws_type="",
        ws_payload={},
        push_title="Título",
        push_body="Cuerpo",
        push_data={"type": "TEST"},
    )


_MANAGER_PATH = "tdservice.app.services.chat_service.manager"
_SCHEDULE_PATH = "tdservice.app.services.chat_service._schedule_notify"
_SEND_PATH = (
    "tdservice.app.services.notification_fcm_service.NotificationService.send_to_users"
)


class RealtimeEventHandlerTests(unittest.TestCase):
    @patch(_SCHEDULE_PATH)
    def test_agenda_solo_a_usuarios_con_conexion_viva(self, mock_schedule):
        with patch(_MANAGER_PATH, _FakeManager(connected_ids=[1])):
            RealtimeEventHandler().handle(_event([1, 2]))

        self.assertEqual(mock_schedule.call_count, 1)

    @patch(_SCHEDULE_PATH)
    def test_no_agenda_nada_si_nadie_esta_conectado(self, mock_schedule):
        with patch(_MANAGER_PATH, _FakeManager(connected_ids=[])):
            RealtimeEventHandler().handle(_event([1, 2]))

        mock_schedule.assert_not_called()

    @patch(_SCHEDULE_PATH)
    def test_no_agenda_nada_si_ws_type_viene_vacio(self, mock_schedule):
        """Publishers sin contenido realtime propio (ver
        notification_fcm_service._publicar_push, TICKET-9) no deben
        disparar ningún WS, ni siquiera a usuarios conectados."""
        with patch(_MANAGER_PATH, _FakeManager(connected_ids=[1, 2])):
            RealtimeEventHandler().handle(_event_sin_ws([1, 2]))

        mock_schedule.assert_not_called()


class PushNotificationEventHandlerTests(unittest.TestCase):
    @patch(_SEND_PATH)
    def test_omite_a_usuarios_con_conexion_viva(self, mock_send):
        with patch(_MANAGER_PATH, _FakeManager(connected_ids=[1])):
            PushNotificationEventHandler().handle(_event([1, 2]))

        mock_send.assert_called_once()
        _, destinatarios, _ = mock_send.call_args[0]
        self.assertEqual(destinatarios, [2])

    @patch(_SEND_PATH)
    def test_no_llama_a_fcm_si_todos_estan_conectados(self, mock_send):
        with patch(_MANAGER_PATH, _FakeManager(connected_ids=[1, 2])):
            PushNotificationEventHandler().handle(_event([1, 2]))

        mock_send.assert_not_called()

    @patch(_SEND_PATH)
    def test_manda_a_todos_si_nadie_esta_conectado(self, mock_send):
        with patch(_MANAGER_PATH, _FakeManager(connected_ids=[])):
            PushNotificationEventHandler().handle(_event([1, 2]))

        mock_send.assert_called_once()
        _, destinatarios, _ = mock_send.call_args[0]
        self.assertEqual(destinatarios, [1, 2])


class EventBusIntegrationTests(unittest.TestCase):
    """Extremo a extremo vía EventBus: valida el criterio de aceptación
    del ticket -- un usuario conectado recibe el evento una sola vez."""

    @patch(_SEND_PATH)
    @patch(_SCHEDULE_PATH)
    def test_usuario_conectado_recibe_solo_por_websocket(
        self, mock_schedule, mock_send
    ):
        bus = EventBus()
        with patch(_MANAGER_PATH, _FakeManager(connected_ids=[1])):
            bus.subscribe(UserNotificationEvent, RealtimeEventHandler().handle)
            bus.subscribe(UserNotificationEvent, PushNotificationEventHandler().handle)
            bus.publish(_event([1]))

        self.assertEqual(mock_schedule.call_count, 1)
        mock_send.assert_not_called()

    @patch(_SEND_PATH)
    @patch(_SCHEDULE_PATH)
    def test_usuario_sin_conexion_recibe_por_push(self, mock_schedule, mock_send):
        bus = EventBus()
        with patch(_MANAGER_PATH, _FakeManager(connected_ids=[])):
            bus.subscribe(UserNotificationEvent, RealtimeEventHandler().handle)
            bus.subscribe(UserNotificationEvent, PushNotificationEventHandler().handle)
            bus.publish(_event([1]))

        mock_schedule.assert_not_called()
        mock_send.assert_called_once()


class PublicarPushTests(unittest.TestCase):
    """notification_fcm_service._publicar_push: el único banner en
    foreground para estos tipos de notificación lo pinta el `onMessage` de
    FCM en el cliente -- el WS solo empuja refrescos de pantalla silenciosos
    (pedido_actualizado, notificacion_nueva). Por eso el push tiene que
    salir siempre, sin importar si el usuario está conectado por WS
    (suprimirlo, como hacía antes vía UserNotificationEvent +
    PushNotificationEventHandler, dejaba al usuario sin campana Y sin
    banner -- el bug reportado en producción)."""

    @patch(
        "tdservice.app.services.notification_fcm_service.NotificationService.send_to_user"
    )
    def test_envia_directo_sin_pasar_por_el_event_bus(self, mock_send_to_user):
        from tdservice.app.services.notification_fcm_service import _publicar_push

        db = object()
        message = {"title": "Título", "body": "Cuerpo", "data": {"type": "TEST"}}
        _publicar_push(db, 42, message)

        mock_send_to_user.assert_called_once_with(db, 42, message)

    @patch(_SEND_PATH)
    def test_llega_el_push_aunque_el_usuario_este_conectado_por_ws(self, mock_send):
        """Caso exacto del bug de producción: usuario con WS vivo no debe
        quedarse sin push."""
        from tdservice.app.services.notification_fcm_service import _publicar_push

        db = object()
        with patch(_MANAGER_PATH, _FakeManager(connected_ids=[1])):
            _publicar_push(db, 1, {"title": "T", "body": "B", "data": {}})

        mock_send.assert_called_once()


if __name__ == "__main__":
    unittest.main()
