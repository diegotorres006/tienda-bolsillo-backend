"""
Unit tests del EventBus (TICKET-7). No requiere base de datos ni
credenciales de Firebase -- ejercita solo tdservice.app.core.events.

Correr con: python -m unittest tests.test_events
"""

import unittest
from dataclasses import dataclass

from tdservice.app.core.events import DomainEvent, EventBus


@dataclass(frozen=True)
class _EventoDePrueba(DomainEvent):
    valor: int


@dataclass(frozen=True)
class _OtroEventoDePrueba(DomainEvent):
    pass


class EventBusTests(unittest.TestCase):
    def test_publish_sin_handlers_no_lanza(self):
        bus = EventBus()
        bus.publish(_EventoDePrueba(valor=1))

    def test_publish_despacha_al_handler_suscrito(self):
        bus = EventBus()
        recibidos: list[_EventoDePrueba] = []
        bus.subscribe(_EventoDePrueba, recibidos.append)

        bus.publish(_EventoDePrueba(valor=42))

        self.assertEqual(len(recibidos), 1)
        self.assertEqual(recibidos[0].valor, 42)

    def test_publish_despacha_a_multiples_handlers(self):
        bus = EventBus()
        primero: list[DomainEvent] = []
        segundo: list[DomainEvent] = []
        bus.subscribe(_EventoDePrueba, primero.append)
        bus.subscribe(_EventoDePrueba, segundo.append)

        bus.publish(_EventoDePrueba(valor=7))

        self.assertEqual(len(primero), 1)
        self.assertEqual(len(segundo), 1)

    def test_publish_no_despacha_a_handlers_de_otro_tipo(self):
        bus = EventBus()
        recibidos: list[DomainEvent] = []
        bus.subscribe(_OtroEventoDePrueba, recibidos.append)

        bus.publish(_EventoDePrueba(valor=1))

        self.assertEqual(recibidos, [])

    def test_publish_no_propaga_excepcion_de_un_handler_y_sigue_con_los_demas(self):
        bus = EventBus()
        llamado: list[DomainEvent] = []

        def falla(_event: DomainEvent) -> None:
            raise RuntimeError("boom")

        bus.subscribe(_EventoDePrueba, falla)
        bus.subscribe(_EventoDePrueba, llamado.append)

        bus.publish(_EventoDePrueba(valor=1))  # no debe lanzar

        self.assertEqual(len(llamado), 1)


if __name__ == "__main__":
    unittest.main()
