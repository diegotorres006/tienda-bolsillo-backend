import base64
import json
import importlib.util
import sys
from pathlib import Path
import unittest
from decimal import Decimal
from uuid import uuid4

import httpx

source = Path(__file__).parents[1] / "src/tdservice/app/services/chas_service.py"
spec = importlib.util.spec_from_file_location("chas_service_unit", source)
module = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = module
spec.loader.exec_module(module)
ChasError, ChasService, verified_status = module.ChasError, module.ChasService, module.verified_status


class ChasServiceTests(unittest.IsolatedAsyncioTestCase):
    async def test_rejects_invalid_auth_header_before_transport(self):
        service = ChasService("https://test.invalid/qr", "u", "dummy\nvalue", "key", "secret", 1, 2)

        def handler(_request):
            self.fail("Invalid credential must not reach the transport")

        async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
            with self.assertRaisesRegex(ChasError, "^Invalid CHAS authentication credentials$"):
                await service.create(client, uuid4(), Decimal("5.74"))

    async def test_create_uses_fixed_amount_and_correlates_remote_response(self):
        ref = uuid4()
        qr = base64.b64encode(b"\x89PNG\r\n\x1a\nmock").decode()
        calls = []

        def handler(request):
            calls.append(request.url.path)
            if request.url.path == "/qr/token":
                self.assertEqual(json.loads(request.content), {})
                self.assertEqual(request.headers["username"], "u")
                self.assertEqual(request.headers["password"], "p")
                return httpx.Response(200, json={"token": "example", "statusCode": 200})
            self.assertEqual(request.headers["Authorization"], "Bearer example")
            self.assertEqual(request.headers["api-key"], "key")
            self.assertEqual(request.headers["api-secret"], "secret")
            self.assertNotIn("username", request.headers)
            self.assertNotIn("password", request.headers)
            self.assertEqual(json.loads(request.content), {
                "type": "dynamic", "mode": "qr", "amount": 5.74,
                "purpose": "Suscripcion Tienda Bolsillo", "expirationTime": 900,
                "salePointId": 1, "serviceId": 2, "transaccionInternalCode": str(ref),
            })
            return httpx.Response(200, json={"status": "ok", "orderId": "orden-1",
                "qr_base64": qr, "expires_at": "2030-11-16T20:30:00Z",
                "transaccionInternalCode": str(ref)})

        service = ChasService("https://test.invalid/qr", "u", "p", "key", "secret", 1, 2)
        async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
            result = await service.create(client, ref, Decimal("5.74"))
        self.assertEqual((result.order_id, result.image), ("orden-1", qr))
        self.assertEqual(calls, ["/qr/token", "/qr/request"])

    async def test_http_200_business_error_and_timeout_never_retry_create(self):
        service = ChasService("https://test.invalid/qr", "u", "p", "key", "secret", 1, 2)
        for timeout in (False, True):
            count = 0
            def handler(request):
                nonlocal count
                if request.url.path.endswith("/token"):
                    return httpx.Response(200, json={"token": "example"})
                count += 1
                if timeout:
                    raise httpx.ReadTimeout("timeout")
                return httpx.Response(200, json={"status": "error", "statusCode": 409})
            async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
                with self.assertRaises(ChasError):
                    await service.create(client, uuid4(), Decimal("5.74"))
            self.assertEqual(count, 1)

    def test_only_matching_remote_order_and_amount_can_approve(self):
        ref = uuid4()
        data = {"status": "APPROVED", "orderId": "orden-1",
                "amount": "5.74", "internalTransactionReference": str(ref)}
        self.assertEqual(verified_status(data, "orden-1", ref, Decimal("5.74")), "APPROVED")
        for patch in ({"amount": "5.75"}, {"amount": "5.741"}, {"amount": "NaN"},
                      {"orderId": "other"}, {"internalTransactionReference": str(uuid4())},
                      {"status": "NEW_STATUS"}, {"statusCode": 409}):
            with self.subTest(patch=patch), self.assertRaises(ChasError):
                verified_status(data | patch, "orden-1", ref, Decimal("5.74"))
        self.assertEqual(verified_status(data | {"status": "REFUND"}, "orden-1", ref, Decimal("5.74")), "REFUNDED")
