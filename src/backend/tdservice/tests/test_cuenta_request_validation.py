import unittest
from types import SimpleNamespace
from unittest.mock import patch

from fastapi import FastAPI
from fastapi.testclient import TestClient

from tdservice.app.api.v1 import cuentas
from tdservice.app.models.enums import EstadoCuentaEnum
from tdservice.app.schemas.request.transaccion import CuentaCreateRequest


class CuentaRequestValidationTests(unittest.TestCase):
    def setUp(self):
        self.payload = {
            'banco_id': 1, 'numero_cuenta': '261109000099',
            'tipo_cuenta': 'AHORROS', 'nombre_titular': 'QA Cliente',
            'ci_ruc': 'QA261109C001', 'email': 'qa@example.com',
        }
        app = FastAPI()
        app.include_router(cuentas.router, prefix='/api')
        app.dependency_overrides[cuentas.get_db] = lambda: object()
        app.dependency_overrides[cuentas.get_current_user] = lambda: SimpleNamespace(
            id=1, proveedor_operado=None,
        )
        self.client = TestClient(app, raise_server_exceptions=False)
        self.addCleanup(self.client.close)

    def test_invalid_account_type_is_422_for_create_and_update_without_saving(self):
        payload = {**self.payload, 'tipo_cuenta': 'INVALID'}
        account = SimpleNamespace(id=1, usuario_id=1, estado=EstadoCuentaEnum.ACTIVO)
        with patch.object(cuentas.banco_repository, 'get_by_id', return_value=SimpleNamespace(id=1)), \
             patch.object(cuentas.cuenta_repository, 'get_by_id', return_value=account), \
             patch.object(cuentas.cuenta_repository, 'get_by_numero_cuenta', return_value=None), \
             patch.object(cuentas.cuenta_repository, 'save') as save:
            for method, path in [('POST', '/api/cuentas/'), ('PATCH', '/api/cuentas/1')]:
                with self.subTest(method=method):
                    response = self.client.request(method, path, json=payload)
                    self.assertEqual(response.status_code, 422)
                    self.assertIn('tipo_cuenta', str(response.json()['detail']))
                    save.assert_not_called()

    def test_supported_account_types_keep_their_json_values(self):
        for account_type in ['AHORROS', 'CORRIENTE']:
            with self.subTest(account_type=account_type):
                result = CuentaCreateRequest.model_validate({**self.payload, 'tipo_cuenta': account_type})
                self.assertEqual(result.model_dump(mode='json'), {**self.payload, 'tipo_cuenta': account_type})


if __name__ == '__main__':
    unittest.main()
