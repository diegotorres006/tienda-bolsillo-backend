"""Probar solo la disponibilidad del simulador, sin base ni pasarela."""

import os
import unittest
from unittest.mock import Mock, patch

from fastapi import FastAPI
from fastapi.testclient import TestClient

from tdservice.app.api.v1 import tarjeta


class CardAvailabilityTests(unittest.TestCase):
    def setUp(self):
        app = FastAPI()
        app.include_router(tarjeta.router)
        app.dependency_overrides[tarjeta.get_db] = lambda: None
        app.dependency_overrides[tarjeta.get_current_user] = lambda: None
        self.client = TestClient(app)
        self.addCleanup(self.client.close)

    def test_simulator_is_unavailable_without_an_explicit_local_environment(self):
        for environment in ("", "production", "staging", "unknown"):
            with self.subTest(environment=environment), patch.dict(os.environ, {"ENVIRONMENT": environment}, clear=True):
                self.assertEqual(self.client.get("/pagos/tarjeta/disponible").json(), {"enabled": False})

    def test_mutations_are_rejected_without_opening_the_simulated_gateway(self):
        gateway = Mock()
        gateway.return_value.verify_webhook_signature.return_value = False
        with patch.dict(os.environ, {"ENVIRONMENT": "production"}, clear=True), patch.object(tarjeta, "CardGatewayClient", gateway):
            for route in ("checkout", "process", "webhook"):
                with self.subTest(route=route):
                    self.assertEqual(self.client.post(f"/pagos/tarjeta/{route}", json={}).status_code, 503)
        gateway.assert_not_called()

    def test_local_environments_keep_the_simulator(self):
        for environment in ("local", "test", "dev", "development"):
            with self.subTest(environment=environment), patch.dict(os.environ, {"ENVIRONMENT": environment}, clear=True):
                self.assertEqual(self.client.get("/pagos/tarjeta/disponible").json(), {"enabled": True})
                self.assertEqual(self.client.post("/pagos/tarjeta/checkout", json={}).status_code, 422)
