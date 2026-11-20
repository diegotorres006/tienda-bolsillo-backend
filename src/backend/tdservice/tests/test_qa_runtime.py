"""Exercise the API lifespan without importing DB, Firebase or real workers."""

import asyncio
from contextlib import ExitStack
import importlib.util
import os
from pathlib import Path
import sys
import types
import unittest
from unittest.mock import AsyncMock, MagicMock, patch

from fastapi import APIRouter
from fastapi.testclient import TestClient


API_PATH = Path(__file__).parents[1] / "src/tdservice/api.py"
WORKERS = (
    "expired_requests_worker", "expired_reservations_worker", "delivery_reminders_worker",
    "subscription_reminders_worker", "expired_accepted_chats_worker", "cleanup_notifications_worker",
    "cleanup_request_images_worker", "orphaned_calls_sweep_worker", "ampliacion_radio_worker",
    "escalamiento_traspaso_worker", "chas_reconciliation_worker", "business_email_worker",
    "deuna_reconciliation_worker",
)


def module(name, **attributes):
    result = types.ModuleType(name)
    result.__dict__.update(attributes)
    return result


class QaRuntimeTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.stack = ExitStack()
        self.addCleanup(self.stack.close)
        self.stack.enter_context(patch.dict(os.environ, {}, clear=True))
        self.seed = MagicMock()
        self.register = MagicMock()
        self.chat = module("tdservice.app.services.chat_service", _main_loop=None)
        self.started = []
        self.stopped = []
        self.worker_mocks = {}
        for name in WORKERS:
            async def worker(name=name):
                self.started.append(name)
                try:
                    await asyncio.Event().wait()
                finally:
                    self.stopped.append(name)
            self.worker_mocks[name] = AsyncMock(side_effect=worker)
        stubs = {
            "tdservice.app.services.chas_checkout": module("chas", chas_reconciliation_worker=self.worker_mocks["chas_reconciliation_worker"]),
            "tdservice.app.services.business_email_outbox": module("outbox", business_email_worker=self.worker_mocks["business_email_worker"]),
            "tdservice": module("tdservice"),
            "tdservice.app": module("tdservice.app"),
            "tdservice.app.services": module("tdservice.app.services", chat_service=self.chat),
            "tdservice.app.services.chat_service": self.chat,
            "tdservice.app.services.admin_seeder": module("seed", seed_admin=self.seed),
            "tdservice.app.api.router": module("router", router_v1=APIRouter()),
            "tdservice.app.api.v1.pagos": module("pagos", deuna_reconciliation_worker=self.worker_mocks["deuna_reconciliation_worker"]),
            "tdservice.app.core.events": module("events", register_event_handlers=self.register),
            "tdservice.app.core.exception_handlers": module(
                "exception_handlers", app_exception_handler=MagicMock(), register_global_exception_handlers=MagicMock(),
            ),
            "tdservice.app.core.exceptions": module("exceptions", BaseAppException=type("BaseAppException", (Exception,), {})),
            "tdservice.app.jobs": module("jobs", **self.worker_mocks),
            "tdservice.app.jobs.subscription_reminders_job": module(
                "subscription_reminders_job", subscription_reminders_worker=self.worker_mocks["subscription_reminders_worker"],
            ),
        }
        self.stack.enter_context(patch.dict(sys.modules, stubs))
        spec = importlib.util.spec_from_file_location("qa_runtime_api", API_PATH)
        self.api = importlib.util.module_from_spec(spec)
        sys.modules[spec.name] = self.api
        spec.loader.exec_module(self.api)

    async def run_lifespan(self):
        async with self.api.lifespan(self.api.app):
            self.assertIs(self.chat._main_loop, asyncio.get_running_loop())
            self.register.assert_called_once_with()
            await asyncio.sleep(0)

    async def test_defaults_skip_admin_seed_and_keep_workers_and_shutdown(self):
        await self.run_lifespan()
        self.seed.assert_not_called()
        self.assertCountEqual(self.started, WORKERS)
        self.assertCountEqual(self.stopped, WORKERS)
        for worker in self.worker_mocks.values():
            worker.assert_awaited_once_with()

    async def test_mail_worker_can_run_without_other_business_workers(self):
        with patch.dict(os.environ, {'ENVIRONMENT':'local','SEED_ADMIN_ENABLED':'false','BACKGROUND_WORKERS_ENABLED':'false','BUSINESS_EMAIL_WORKER_ENABLED':'true'}):
            await self.run_lifespan()
        self.assertEqual(self.started, ['business_email_worker'])
        self.assertEqual(self.stopped, ['business_email_worker'])

    async def test_local_qa_disables_mutations_but_keeps_functional_setup(self):
        for environment in ("dev", "development", "local", "test"):
            with self.subTest(environment=environment), patch.dict(os.environ, {
                "ENVIRONMENT": environment, "SEED_ADMIN_ENABLED": "false", "BACKGROUND_WORKERS_ENABLED": "false",
            }):
                self.register.reset_mock()
                await self.run_lifespan()
        self.seed.assert_not_called()
        for worker in self.worker_mocks.values():
            worker.assert_not_called()
        self.assertEqual(self.started, [])
        self.assertEqual(self.stopped, [])

    async def test_seed_and_workers_can_be_disabled_independently(self):
        with patch.dict(os.environ, {"ENVIRONMENT": "test", "SEED_ADMIN_ENABLED": "false"}):
            await self.run_lifespan()
        self.seed.assert_not_called()
        self.assertCountEqual(self.started, WORKERS)
        self.register.reset_mock()
        self.started.clear()
        self.stopped.clear()
        with patch.dict(os.environ, {
            "ENVIRONMENT": "test", "BACKGROUND_WORKERS_ENABLED": "false", "SEED_ADMIN_ENABLED": "true",
            "SEED_ADMIN_EMAIL": "qa-admin@example.test", "SEED_ADMIN_PASSWORD": "test-only-not-a-real-password",
        }):
            await self.run_lifespan()
        self.seed.assert_called_once_with("qa-admin@example.test", "test-only-not-a-real-password")
        self.assertEqual(self.started, [])
        self.assertEqual(self.stopped, [])

    async def test_nonlocal_rejects_admin_opt_in_and_worker_opt_out_before_side_effects(self):
        for flag, value in (("SEED_ADMIN_ENABLED", "true"), ("BACKGROUND_WORKERS_ENABLED", "false")):
            for environment in (None, "production", "staging", "unknown"):
                env = {flag: value}
                if environment:
                    env["ENVIRONMENT"] = environment
                with self.subTest(flag=flag, environment=environment), patch.dict(os.environ, env, clear=True):
                    with self.assertRaisesRegex(RuntimeError, flag):
                        await self.run_lifespan()
        self.register.assert_not_called()
        self.seed.assert_not_called()
        self.assertIsNone(self.chat._main_loop)
        for worker in self.worker_mocks.values():
            worker.assert_not_called()

    async def test_production_can_explicitly_leave_admin_seed_disabled(self):
        with patch.dict(os.environ, {"ENVIRONMENT": "production", "SEED_ADMIN_ENABLED": "false"}):
            await self.run_lifespan()
        self.seed.assert_not_called()
        self.assertCountEqual(self.started, WORKERS)

    async def test_admin_opt_in_requires_both_local_credentials_before_side_effects(self):
        for missing in ("SEED_ADMIN_EMAIL", "SEED_ADMIN_PASSWORD"):
            env = {"ENVIRONMENT": "test", "SEED_ADMIN_ENABLED": "true",
                   "SEED_ADMIN_EMAIL": "qa-admin@example.test", "SEED_ADMIN_PASSWORD": "test-only-not-a-real-password"}
            env[missing] = " "
            with self.subTest(missing=missing), patch.dict(os.environ, env, clear=True):
                with self.assertRaisesRegex(RuntimeError, missing):
                    await self.run_lifespan()
        self.register.assert_not_called()
        self.seed.assert_not_called()

    async def test_invalid_flags_reject_startup(self):
        for flag in ("SEED_ADMIN_ENABLED", "BACKGROUND_WORKERS_ENABLED"):
            with self.subTest(flag=flag), patch.dict(os.environ, {"ENVIRONMENT": "test", flag: "typo"}):
                with self.assertRaisesRegex(RuntimeError, flag):
                    await self.run_lifespan()
        self.register.assert_not_called()
        self.seed.assert_not_called()

    async def test_existing_http_and_cors_contracts_stay_unchanged(self):
        with TestClient(self.api.app) as client:
            self.assertEqual(client.post("/test", json={"query": "ping"}).json(), {"result": "pong"})
            response = client.post("/test", json={"query": "other"})
            self.assertEqual((response.status_code, response.json()), (400, {"detail": "Invalid value."}))
            self.assertEqual(client.options("/anything").status_code, 200)
            response = client.get("/verify", params={"code": "a1b2"})
            self.assertEqual(response.status_code, 200)
            self.assertIn("tiendabolsillo://verify?code=a1b2", response.text)
            response = client.get("/verify", params={"code": '<script>'})
            self.assertIn("Este link no es válido", response.text)
            self.assertNotIn("<script>", response.text)
            response = client.options("/test", headers={"Origin": "http://localhost:3000", "Access-Control-Request-Method": "POST"})
            self.assertEqual(response.headers["access-control-allow-origin"], "http://localhost:3000")
        self.assertEqual(self.api._cors_origins()[0], "http://localhost:3000")
        with patch.dict(os.environ, {"CORS_ALLOWED_ORIGINS": "https://example.invalid, http://localhost:1234", "CORS_ALLOW_CREDENTIALS": "false"}):
            self.assertEqual(self.api._cors_origins(), ["https://example.invalid", "http://localhost:1234"])
            self.assertFalse(self.api._env_bool("CORS_ALLOW_CREDENTIALS", True))


if __name__ == "__main__":
    unittest.main()
