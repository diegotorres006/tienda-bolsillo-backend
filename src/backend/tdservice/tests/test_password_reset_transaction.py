import asyncio
import unittest
from datetime import UTC, datetime, timedelta
from unittest.mock import patch

from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import sessionmaker

from tdservice.app.core.exceptions import ExpiredResetTokenError, InvalidResetTokenError
from tdservice.app.models.PasswordReset import PasswordReset
from tdservice.app.models.Usuario import Usuario
from tdservice.app.models.enums import EstadoPasswordResetEnum
from tdservice.app.schemas.request.reset_password import ResetPasswordRequest
from tdservice.app.services import password_update_service as service


class PasswordResetRouteTests(unittest.TestCase):
    def test_reset_routes_keep_sync_work_off_the_asgi_event_loop(self):
        from tdservice.app.api.v1 import auth

        class Update:
            @staticmethod
            def in_event_loop():
                try:
                    asyncio.get_running_loop()
                except RuntimeError:
                    return False
                return True

            def verify_reset_code(self, email, code):
                return {"message": email, "valid": not self.in_event_loop()}

            def reset_password(self, request):
                return {"message": request.email or "legacy", "success": not self.in_event_loop()}

        app = FastAPI()
        app.include_router(auth.router)
        app.dependency_overrides[auth.get_db] = lambda: None
        app.dependency_overrides[auth.get_password_update_service] = Update
        email = "fixture@example.com"
        code = {"code": "123456"}
        reset = {**code, "new_password": "fixture-new"}
        cases = [
            ("/auth/verify-reset-code", {**code, "email": email}, {"message": email, "valid": True}),
            ("/auth/reset-password", {**reset, "email": email}, {"message": email, "success": True}),
            ("/auth/reset-password", reset, {"message": "legacy", "success": True}),
        ]
        with TestClient(app) as client:
            for path, body, expected in cases:
                with self.subTest(path=path, scoped="email" in body):
                    response = client.post(path, json=body)
                    self.assertEqual(response.status_code, 200)
                    self.assertEqual(response.json(), expected)


class PasswordResetTransactionTests(unittest.TestCase):
    def setUp(self):
        self.engine = create_engine("sqlite://")
        self.addCleanup(self.engine.dispose)
        Usuario.__table__.create(self.engine)
        PasswordReset.__table__.create(self.engine)
        self.session = sessionmaker(self.engine, autoflush=False)
        now = datetime.now(UTC)
        with self.session.begin() as db:
            user = Usuario(email="fixture@example.com", password_hash="original-fixture")
            db.add(user)
            db.flush()
            self.user_id = user.id
            resets = [PasswordReset(usuario_id=user.id, email=user.email, code_hash=code_hash,
                                    expires_at=now + timedelta(minutes=5), created_at=now - timedelta(seconds=age))
                      for code_hash, age in (("earlier-fixture", 2), ("current-fixture", 1))]
            db.add_all(resets)
            db.flush()
            self.earlier, self.current = (r.id for r in resets)

    def test_scoped_verification_checks_only_the_current_issue(self):
        with self.session() as db, patch.object(service, "verify_password", return_value=False) as verify:
            with self.assertRaises(InvalidResetTokenError):
                service.PasswordUpdateService(db).verify_reset_code("fixture@example.com", "123456")
        verify.assert_called_once_with("123456", "current-fixture")
        with self.session() as db:
            self.assertEqual(db.get(PasswordReset, self.current).intentos_fallidos, 1)
            self.assertEqual(db.get(PasswordReset, self.earlier).intentos_fallidos, 0)

    def test_scoped_expiry_rejects_before_hash_verification(self):
        with self.session.begin() as db:
            db.get(PasswordReset, self.current).expires_at = datetime.now(UTC) - timedelta(seconds=1)
        with self.session() as db, patch.object(service, "verify_password", return_value=True) as verify:
            with self.assertRaises(ExpiredResetTokenError):
                service.PasswordUpdateService(db).verify_reset_code("fixture@example.com", "123456")
        verify.assert_not_called()

    def test_failed_consumption_rolls_back_the_password_and_other_active_issues(self):
        with self.engine.begin() as conn:
            conn.execute(text("""
                CREATE TRIGGER abort_consumption BEFORE UPDATE OF used_at ON password_resets
                WHEN NEW.used_at IS NOT NULL BEGIN SELECT RAISE(ABORT, 'fixture write aborted'); END
            """))
        req = ResetPasswordRequest(email="fixture@example.com", code="123456", new_password="fixture-new")
        with self.session() as db, patch.object(service, "verify_password", side_effect=lambda _, h: h == "current-fixture"), \
                patch.object(service, "get_password_hash", return_value="new-hash-fixture"):
            with self.assertRaises(IntegrityError):
                service.PasswordUpdateService(db).reset_password(req)
            db.rollback()
        with self.session() as db:
            self.assertEqual(db.get(Usuario, self.user_id).password_hash, "original-fixture")
            self.assertIsNone(db.get(PasswordReset, self.current).used_at)
            self.assertEqual(db.get(PasswordReset, self.earlier).estado, EstadoPasswordResetEnum.ACTIVO)

    def test_previous_mobile_request_shape_still_consumes_one_issue_and_invalidates_siblings(self):
        req = ResetPasswordRequest(code="123456", new_password="fixture-new")
        with self.session() as db, patch.object(service, "verify_password", side_effect=lambda _, h: h == "current-fixture"), \
                patch.object(service, "get_password_hash", return_value="new-hash-fixture"):
            self.assertTrue(service.PasswordUpdateService(db).reset_password(req).success)
        with self.session() as db:
            self.assertEqual(db.get(Usuario, self.user_id).password_hash, "new-hash-fixture")
            self.assertIsNotNone(db.get(PasswordReset, self.current).used_at)
            self.assertEqual(db.get(PasswordReset, self.earlier).estado, EstadoPasswordResetEnum.INACTIVO)
