"""
Unit tests de ChatConnectionManager (TICKET-11): soporte multi-conexión
por usuario. No abre sockets reales -- usa un doble de WebSocket.

Correr con: python -m unittest tests.test_chat_connection_manager
"""

import asyncio
from inspect import CORO_CLOSED, getcoroutinestate
import unittest
from unittest.mock import Mock, patch

from tdservice.app.services import chat_service
from tdservice.app.services.chat_service import ChatConnectionManager


class _FakeWebSocket:
    def __init__(self, fail: bool = False):
        self.accepted = False
        self.sent: list[dict] = []
        self.fail = fail

    async def accept(self) -> None:
        self.accepted = True

    async def send_json(self, payload: dict) -> None:
        if self.fail:
            raise RuntimeError("boom")
        self.sent.append(payload)


def _run(coro):
    return asyncio.run(coro)


class NotifySchedulerTests(unittest.TestCase):
    def test_discards_the_coroutine_when_there_is_no_running_loop(self):
        async def notification():
            self.fail("No se debe ejecutar la notificación sin loop")

        coro = notification()
        self.addCleanup(coro.close)
        with patch.object(chat_service, "_main_loop", None):
            chat_service._schedule_notify(coro)
        self.assertEqual(getcoroutinestate(coro), CORO_CLOSED)

    def test_discards_the_coroutine_when_loop_closes_before_enqueue(self):
        async def notification():
            pass

        coro = notification()
        self.addCleanup(coro.close)
        loop = Mock(is_running=Mock(return_value=True))
        with patch.object(chat_service, "_main_loop", loop), patch.object(
            asyncio, "run_coroutine_threadsafe", side_effect=RuntimeError("Event loop is closed")
        ):
            chat_service._schedule_notify(coro)
        self.assertEqual(getcoroutinestate(coro), CORO_CLOSED)

    def test_notifies_once_with_a_running_loop(self):
        received = []

        async def scenario():
            done = asyncio.Event()

            async def notification():
                received.append("entregada")
                done.set()

            with patch.object(chat_service, "_main_loop", asyncio.get_running_loop()):
                chat_service._schedule_notify(notification())
                await asyncio.wait_for(done.wait(), timeout=2)

        _run(scenario())
        self.assertEqual(received, ["entregada"])


class ChatConnectionManagerTests(unittest.TestCase):
    def test_un_usuario_puede_tener_varias_conexiones_vivas(self):
        mgr = ChatConnectionManager()
        ws1, ws2 = _FakeWebSocket(), _FakeWebSocket()

        _run(mgr.connect(1, ws1))
        _run(mgr.connect(1, ws2))

        self.assertTrue(mgr.has_connection(1))
        self.assertEqual(len(mgr._connections[1]), 2)

    def test_send_to_user_hace_broadcast_a_todas_las_conexiones(self):
        mgr = ChatConnectionManager()
        ws1, ws2 = _FakeWebSocket(), _FakeWebSocket()
        _run(mgr.connect(1, ws1))
        _run(mgr.connect(1, ws2))

        entregado = _run(mgr.send_to_user(1, {"type": "ping"}))

        self.assertTrue(entregado)
        self.assertEqual(ws1.sent, [{"type": "ping"}])
        self.assertEqual(ws2.sent, [{"type": "ping"}])

    def test_desconectar_una_conexion_no_afecta_a_las_demas(self):
        mgr = ChatConnectionManager()
        ws1, ws2 = _FakeWebSocket(), _FakeWebSocket()
        _run(mgr.connect(1, ws1))
        _run(mgr.connect(1, ws2))

        mgr.disconnect(1, ws1)

        self.assertTrue(mgr.has_connection(1))
        self.assertEqual(len(mgr._connections[1]), 1)
        self.assertIn(ws2, mgr._connections[1])

        _run(mgr.send_to_user(1, {"type": "ping2"}))
        self.assertEqual(ws2.sent, [{"type": "ping2"}])
        self.assertEqual(ws1.sent, [])

    def test_desconectar_la_ultima_conexion_limpia_el_estado(self):
        mgr = ChatConnectionManager()
        ws1 = _FakeWebSocket()
        _run(mgr.connect(1, ws1))

        mgr.disconnect(1, ws1)

        self.assertFalse(mgr.has_connection(1))
        self.assertNotIn(1, mgr._active_chat)

    def test_un_envio_fallido_solo_desconecta_esa_conexion(self):
        mgr = ChatConnectionManager()
        ws_ok, ws_bad = _FakeWebSocket(), _FakeWebSocket(fail=True)
        _run(mgr.connect(1, ws_bad))
        _run(mgr.connect(1, ws_ok))

        entregado = _run(mgr.send_to_user(1, {"type": "x"}))

        self.assertTrue(entregado, "debe reportar éxito porque ws_ok sí recibió")
        self.assertEqual(len(mgr._connections[1]), 1)
        self.assertIn(ws_ok, mgr._connections[1])


if __name__ == "__main__":
    unittest.main()
