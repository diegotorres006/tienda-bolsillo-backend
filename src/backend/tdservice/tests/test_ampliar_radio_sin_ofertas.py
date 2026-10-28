"""
Unit tests de RequestService.ampliar_radio_sin_ofertas -- en particular el
caso de la solicitud 27 en producción: un proveedor (TIENDA sport) se activó
DESPUÉS de que la solicitud ya había llegado a su radio máximo, y nunca fue
avisado porque `radio_busqueda_km < tope` la sacaba del barrido para
siempre. El fix quita ese tope del filtro y sigue re-chequeando la franja de
avisados sin volver a ampliar el radio.

Correr con: python -m unittest tests.test_ampliar_radio_sin_ofertas
"""

import unittest
from dataclasses import dataclass, field
from datetime import datetime
from decimal import Decimal
from unittest.mock import MagicMock, patch

from tdservice.app.services.request_service import RequestService

_MODULE = "tdservice.app.services.request_service"
# Naive a propósito: el código bajo prueba usa datetime.now() (también naive,
# ver DTZ005 en pyproject.toml) para tocar updated_at -- mezclar aware/naive
# acá rompería la comparación en assertGreater.
_HACE_MUCHO = datetime(2026, 1, 1)  # noqa: DTZ001


@dataclass
class _FakeSolicitud:
    id: int
    radio_busqueda_km: Decimal
    radio_ampliado_veces: int = 0
    categoria_id: int | None = 5
    categorias: list = field(default_factory=list)
    latitud: Decimal = Decimal("-2.8974072")
    longitud: Decimal = Decimal("-79.0041726")
    titulo: str = "Pedido de prueba"
    updated_at: datetime = field(default_factory=lambda: _HACE_MUCHO)


def _db_devolviendo(solicitud) -> MagicMock:
    """db.query(Solicitud).outerjoin(...).filter(...).all() -> [solicitud]."""
    db = MagicMock()
    db.query.return_value.outerjoin.return_value.filter.return_value.all.return_value = [
        solicitud
    ]
    return db


class AmpliarRadioEnTopeTests(unittest.TestCase):
    """Caso solicitud 27: ya en el radio máximo, un proveedor nuevo entra."""

    def setUp(self):
        self.solicitud = _FakeSolicitud(
            id=27, radio_busqueda_km=Decimal(15), radio_ampliado_veces=5
        )
        self.db = _db_devolviendo(self.solicitud)

    @patch(f"{_MODULE}.event_bus")
    @patch(f"{_MODULE}.get_solicitud_by_id")
    @patch(f"{_MODULE}.usuarios_proveedores_en_radio")
    @patch(f"{_MODULE}.usuarios_ya_avisados")
    @patch(f"{_MODULE}.get_valor")
    def test_avisa_al_proveedor_nuevo_sin_ampliar_mas_el_radio(
        self,
        mock_get_valor,
        mock_ya_avisados,
        mock_en_radio,
        mock_get_solicitud,
        mock_event_bus,
    ):
        mock_get_valor.side_effect = lambda db, clave, default: {
            "descubrimiento_ampliacion_radio_km": 2,
            "descubrimiento_radio_maximo_km": 15,
            "descubrimiento_minutos_sin_ofertas": 5,
        }[clave]
        # usuario 5 (DK) ya fue avisado antes; usuario 6 (TIENDA sport) recién
        # activó su local y ahora también cae dentro del radio máximo.
        mock_ya_avisados.return_value = {5}
        mock_en_radio.return_value = [5, 6]
        mock_get_solicitud.return_value = self.solicitud

        service = RequestService()
        with patch.object(service, "_avisar_proveedores_en_vivo") as mock_avisar:
            resultado = service.ampliar_radio_sin_ofertas(self.db)

        # No hay radio que ampliar: sigue en el tope, y el contador de
        # ampliaciones no debe tocarse por un simple re-chequeo.
        self.assertEqual(self.solicitud.radio_busqueda_km, Decimal(15))
        self.assertEqual(self.solicitud.radio_ampliado_veces, 5)
        # Pero sí debe re-programarse para el próximo chequeo.
        self.assertGreater(self.solicitud.updated_at, _HACE_MUCHO)
        self.db.commit.assert_called_once()

        self.assertEqual(resultado, 1)
        mock_avisar.assert_called_once()
        _, _, _evento = mock_avisar.call_args.args[:3]
        self.assertEqual(mock_avisar.call_args.kwargs["usuarios"], [6])

        mock_event_bus.publish.assert_called_once()
        dispatch_event = mock_event_bus.publish.call_args.args[0]
        self.assertEqual(dispatch_event.args, (27, "Pedido de prueba", {5}, [6]))

    @patch(f"{_MODULE}.event_bus")
    @patch(f"{_MODULE}.get_solicitud_by_id")
    @patch(f"{_MODULE}.usuarios_proveedores_en_radio")
    @patch(f"{_MODULE}.usuarios_ya_avisados")
    @patch(f"{_MODULE}.get_valor")
    def test_no_avisa_nada_si_nadie_nuevo_entra(
        self,
        mock_get_valor,
        mock_ya_avisados,
        mock_en_radio,
        mock_get_solicitud,
        mock_event_bus,
    ):
        mock_get_valor.side_effect = lambda db, clave, default: {
            "descubrimiento_ampliacion_radio_km": 2,
            "descubrimiento_radio_maximo_km": 15,
            "descubrimiento_minutos_sin_ofertas": 5,
        }[clave]
        mock_ya_avisados.return_value = {5, 6}
        mock_en_radio.return_value = [5, 6]

        service = RequestService()
        with patch.object(service, "_avisar_proveedores_en_vivo") as mock_avisar:
            service.ampliar_radio_sin_ofertas(self.db)

        mock_avisar.assert_not_called()
        mock_event_bus.publish.assert_not_called()
        # Igual se re-programa el chequeo, aunque no haya nadie nuevo.
        self.assertGreater(self.solicitud.updated_at, _HACE_MUCHO)


class AmpliarRadioTodaviaCreciendoTests(unittest.TestCase):
    """Comportamiento existente: por debajo del tope, el radio sigue
    ampliándose como antes -- este fix no debía tocar ese camino."""

    def setUp(self):
        self.solicitud = _FakeSolicitud(
            id=40, radio_busqueda_km=Decimal(5), radio_ampliado_veces=1
        )
        self.db = _db_devolviendo(self.solicitud)

    @patch(f"{_MODULE}.event_bus")
    @patch(f"{_MODULE}.get_solicitud_by_id")
    @patch(f"{_MODULE}.usuarios_proveedores_en_radio")
    @patch(f"{_MODULE}.usuarios_ya_avisados")
    @patch(f"{_MODULE}.get_valor")
    def test_amplia_el_radio_y_avisa_a_la_franja_nueva(
        self,
        mock_get_valor,
        mock_ya_avisados,
        mock_en_radio,
        mock_get_solicitud,
        mock_event_bus,
    ):
        mock_get_valor.side_effect = lambda db, clave, default: {
            "descubrimiento_ampliacion_radio_km": 2,
            "descubrimiento_radio_maximo_km": 15,
            "descubrimiento_minutos_sin_ofertas": 5,
        }[clave]
        mock_ya_avisados.return_value = set()
        mock_en_radio.return_value = [9]
        mock_get_solicitud.return_value = self.solicitud

        service = RequestService()
        with patch.object(service, "_avisar_proveedores_en_vivo") as mock_avisar:
            service.ampliar_radio_sin_ofertas(self.db)

        self.assertEqual(self.solicitud.radio_busqueda_km, Decimal(7))
        self.assertEqual(self.solicitud.radio_ampliado_veces, 2)
        mock_avisar.assert_called_once()
        self.assertEqual(mock_avisar.call_args.kwargs["usuarios"], [9])


if __name__ == "__main__":
    unittest.main()
