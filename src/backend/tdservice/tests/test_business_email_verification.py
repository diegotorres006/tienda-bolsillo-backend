import json
import os
import re
import threading
import time
from datetime import datetime, timedelta
from types import SimpleNamespace
import unittest
from unittest.mock import MagicMock, call, patch

os.environ.setdefault("ENVIRONMENT", "test")
os.environ.setdefault("FIREBASE_ENABLED", "false")
os.environ.setdefault("SEED_ADMIN_ENABLED", "false")
os.environ.setdefault("BACKGROUND_WORKERS_ENABLED", "false")
os.environ.setdefault("DB_HOST", "127.0.0.1")
os.environ.setdefault("DB_PORT", "5432")
os.environ.setdefault("DB_NAME", "mi_app_db")
os.environ.setdefault("DB_USER", "admin")
os.environ.setdefault("DB_PASSWORD", "PostgresSecure123!")
os.environ.setdefault("ACCOUNTS_ENCRYPTION_KEY", "test-accounts-encryption-key-32-bytes")
os.environ.setdefault("ACCOUNTS_HMAC_KEY", "test-accounts-hmac-key-32-bytes")

from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from tdservice.app.api.v1 import business_email_auth
from tdservice.app.core.database import get_db
from tdservice.app.core.exception_handlers import (
    app_exception_handler,
    register_global_exception_handlers,
)
from tdservice.app.core.exceptions import BaseAppException, RUCAlreadyExistsError
from tdservice.app.core.rate_limit import _buckets
from tdservice.app.models import (
    BusinessEmailVerification,
    EstadoUsuarioEnum,
    RolUsuarioEnum,
    TipoDocumentoEnum,
    Usuario,
)
from tdservice.app.schemas.response.usuario import UsuarioProveedorSignupResponse
from tdservice.app.utils.password import hash_password


def _build_signup_payload(
    *,
    email: str = "negocio@example.com",
    password: str = "ClaveSegura123!",
    phone: str = "0991234567",
    terms: bool = True,
    data_policy: bool = True,
) -> dict:
    return {
        "usuario": {
            "email": email,
            "password": password,
            "acepta_terminos": terms,
            "acepta_uso_datos": data_policy,
        },
        "nombre_comercial": "Tienda Don Pepe",
        "categoria_ids": [1],
        "locales": [
            {
                "tipo_local": "MATRIZ",
                "nombre_local": "Local matriz",
                "telefonos": [{"tipo_telefono": "PRINCIPAL", "numero": phone}],
                "direcciones": [
                    {
                        "tipo_direccion": "LOCAL_PRINCIPAL",
                        "referencia": "Av. Solano y Remigio Crespo",
                        "latitud": -2.90055,
                        "longitud": -79.00453,
                        "es_principal": True,
                        "provincia_id": 1,
                        "canton_id": 1,
                        "parroquia_id": 1,
                    }
                ],
                "activo_recibir_solicitudes": True,
            }
        ],
        "cuentas": [
            {
                "banco_id": 1,
                "numero_cuenta": "2200123456",
                "tipo_cuenta": "AHORROS",
                "nombre_titular": "Juan Perez",
                "ci_ruc": "0102030400",
                "email": email,
            }
        ],
        "ruc": "0102030405001",
        "cedula": "0102030405",
        "razon_social": "Perez Juan",
        "tipo_persona": "N",
        "primer_nombre_representante": "Juan",
        "segundo_nombre_representante": "Carlos",
        "apellido_paterno_representante": "Perez",
        "apellido_materno_representante": "Lopez",
        "fecha_nacimiento_representante": "1990-05-10",
        "sexo_representante": "M",
        "fecha_inicio_actividad_comercial": "2020-01-15",
    }


def _fake_signup_response(email: str) -> UsuarioProveedorSignupResponse:
    now = datetime.now().isoformat()
    return UsuarioProveedorSignupResponse.model_validate({
        "usuario": {
            "id": 77,
            "email": email,
            "cuenta_concurrente": False,
            "acepta_terminos": True,
            "acepta_uso_datos": True,
            "fecha_aceptacion_terminos": now,
            "fecha_aceptacion_datos": now,
            "ultimo_acceso": None,
            "bloqueado_hasta": None,
            "estado": EstadoUsuarioEnum.PENDIENTE.value,
            "created_at": now,
            "updated_at": now,
            "roles": [{"id": 1, "rol": RolUsuarioEnum.PROVEEDOR.value, "activo": True}],
            "cliente_id": None,
            "proveedor_id": 44,
        },
        "proveedor": {
            "id": 44,
            "usuario_id": 77,
            "codigo_proveedor": "PR-NAT-0001",
            "tipo_persona": "N",
            "razon_social": "Perez Juan",
            "nombre_comercial": "Tienda Don Pepe",
            "ruc": "0102030405001",
            "estado": "PENDIENTE",
            "created_at": now,
            "updated_at": now,
        },
        "cuentas": [],
        "solicitud_id": 321,
    })


class BusinessEmailVerificationTests(unittest.TestCase):
    def setUp(self):
        _buckets.clear()
        self.engine = create_engine(
            "sqlite:///:memory:",
            connect_args={"check_same_thread": False},
            poolclass=StaticPool,
        )
        BusinessEmailVerification.__table__.create(bind=self.engine)
        Usuario.__table__.create(bind=self.engine)
        self.SessionLocal = sessionmaker(
            bind=self.engine, autocommit=False, autoflush=False
        )

        app = FastAPI()
        app.add_exception_handler(BaseAppException, app_exception_handler)
        register_global_exception_handlers(app)
        app.include_router(business_email_auth.router, prefix="/api")

        def override_get_db():
            db = self.SessionLocal()
            try:
                yield db
            finally:
                db.close()

        app.dependency_overrides[get_db] = override_get_db
        self.client = TestClient(app, raise_server_exceptions=False)
        self.addCleanup(self.client.close)

    def _request_payload(self, **overrides):
        base = {
            "usuario": {
                "email": overrides.get("email", "Negocio@Example.com"),
                "password": overrides.get("password", "ClaveSegura123!"),
                "acepta_terminos": overrides.get("acepta_terminos", True),
                "acepta_uso_datos": overrides.get("acepta_uso_datos", True),
            },
            "telefono": overrides.get("telefono", "0991234567"),
        }
        if "challenge" in overrides:
            base["challenge"] = overrides["challenge"]
        return base

    def _issue_and_verify(self, *, email="negocio@example.com"):
        sent_codes = []
        sent_event = threading.Event()

        def fake_send(*, email, code, user_name=None, expires_in_minutes=None):
            sent_codes.append((email, code))
            sent_event.set()
            return True

        with patch(
            "tdservice.app.services.business_email_verification_service.EmailService.send_verification_email",
            side_effect=fake_send,
        ):
            res = self.client.post(
                "/api/auth/business-email/request",
                json=self._request_payload(email=email),
            )
            self.assertEqual(res.status_code, 200, res.text)
            self.assertTrue(sent_event.wait(timeout=2.0))
        data = res.json()
        code = sent_codes[-1][1]
        verify_res = self.client.post(
            "/api/auth/business-email/verify",
            json={
                "email": data["email"],
                "challenge": data["challenge"],
                "code": code,
            },
        )
        self.assertEqual(verify_res.status_code, 200, verify_res.text)
        return data, code, verify_res.json()["verification_proof"]

    def test_request_stores_hashed_secrets_sends_hex_code_and_avoids_creating_user(self):
        captured = []
        sent_event = threading.Event()

        def fake_send(*, email, code, user_name=None, expires_in_minutes=None):
            captured.append((email, code))
            sent_event.set()
            return True

        with patch(
            "tdservice.app.services.business_email_verification_service.EmailService.send_verification_email",
            side_effect=fake_send,
        ):
            res = self.client.post(
                "/api/auth/business-email/request",
                json=self._request_payload(),
            )
            self.assertEqual(res.status_code, 200, res.text)
            self.assertTrue(sent_event.wait(timeout=2.0))
        body = res.json()
        self.assertEqual(body["email"], "negocio@example.com")
        self.assertGreaterEqual(len(body["challenge"]), 40)
        self.assertEqual(len(captured), 1)
        sent_email, sent_code = captured[0]
        self.assertEqual(sent_email, "negocio@example.com")
        self.assertRegex(sent_code, r"^[0-9a-f]{6}$")

        with self.SessionLocal() as db:
            row = db.query(BusinessEmailVerification).one()
            self.assertEqual(row.email, "negocio@example.com")
            self.assertEqual(row.telefono, "0991234567")
            self.assertNotEqual(row.code_hmac, sent_code)
            self.assertNotEqual(row.challenge_hash, body["challenge"])
            self.assertNotEqual(row.password_hash, "ClaveSegura123!")
            self.assertIsNone(row.proof_hash)
            self.assertEqual(db.query(Usuario).count(), 0)

    def test_request_rejects_existing_email_case_insensitive_without_sending_mail(self):
        with self.SessionLocal() as db:
            db.add(Usuario(email="Existente@Example.com", password_hash=hash_password("ClaveSegura123!")))
            db.commit()

        with patch(
            "tdservice.app.services.business_email_verification_service.EmailService.send_verification_email"
        ) as mock_send:
            res = self.client.post(
                "/api/auth/business-email/request",
                json=self._request_payload(email="existente@example.com"),
            )
        self.assertEqual(res.status_code, 409)
        mock_send.assert_not_called()

    def test_request_dispatches_email_in_background_and_returns_immediately(self):
        gate = threading.Event()
        completed = threading.Event()
        captured = []

        def slow_send(*, email, code, user_name=None, expires_in_minutes=None):
            gate.wait(timeout=2.0)
            captured.append((email, code))
            completed.set()
            return True

        with patch(
            "tdservice.app.services.business_email_verification_service.EmailService.send_verification_email",
            side_effect=slow_send,
        ):
            started = time.perf_counter()
            res = self.client.post(
                "/api/auth/business-email/request",
                json=self._request_payload(),
            )
            elapsed = time.perf_counter() - started
            self.assertEqual(res.status_code, 200, res.text)
            # La respuesta HTTP debe volver antes de que el hilo SMTP termine.
            self.assertFalse(completed.is_set())
            self.assertLess(elapsed, 1.0)
            gate.set()
            self.assertTrue(completed.wait(timeout=2.0))
        self.assertEqual(len(captured), 1)

        _buckets.clear()
        with self.SessionLocal() as db:
            db.query(BusinessEmailVerification).delete()
            db.commit()

        for effect in ([False], [RuntimeError("smtp down")]):
            with self.subTest(effect=effect):
                _buckets.clear()
                with self.SessionLocal() as db:
                    db.query(BusinessEmailVerification).delete()
                    db.commit()
                attempted = threading.Event()

                def failing_send(*, email, code, user_name=None, expires_in_minutes=None):
                    attempted.set()
                    val = effect[0]
                    if isinstance(val, Exception):
                        raise val
                    return val

                with patch(
                    "tdservice.app.services.business_email_verification_service.EmailService.send_verification_email",
                    side_effect=failing_send,
                ):
                    res = self.client.post(
                        "/api/auth/business-email/request",
                        json=self._request_payload(),
                    )
                    self.assertEqual(res.status_code, 200)
                    self.assertTrue(attempted.wait(timeout=2.0))

    def test_request_rejects_invalid_phone_legal_and_whitespace_password(self):
        invalid_cases = [
            self._request_payload(telefono="0812345678"),
            self._request_payload(acepta_terminos=False),
            self._request_payload(acepta_uso_datos=False),
            self._request_payload(password="        "),
        ]
        with patch(
            "tdservice.app.services.business_email_verification_service.EmailService.send_verification_email"
        ) as mock_send:
            for payload in invalid_cases:
                res = self.client.post("/api/auth/business-email/request", json=payload)
                self.assertIn(res.status_code, (400, 422))
        mock_send.assert_not_called()

    def test_resend_enforces_cooldown_and_rotates_code_and_challenge(self):
        codes = []
        sent_event = threading.Event()

        def fake_send(*, email, code, user_name=None, expires_in_minutes=None):
            codes.append(code)
            sent_event.set()
            return True

        with patch(
            "tdservice.app.services.business_email_verification_service.EmailService.send_verification_email",
            side_effect=fake_send,
        ):
            first = self.client.post(
                "/api/auth/business-email/request",
                json=self._request_payload(),
            ).json()
            self.assertTrue(sent_event.wait(timeout=2.0))

            too_soon = self.client.post(
                "/api/auth/business-email/request",
                json=self._request_payload(challenge=first["challenge"]),
            )
            self.assertEqual(too_soon.status_code, 429)
            self.assertEqual(len(codes), 1)

            with self.SessionLocal() as db:
                row = db.query(BusinessEmailVerification).one()
                row.last_sent_at = datetime.now() - timedelta(seconds=61)
                db.commit()

            wrong_challenge = self.client.post(
                "/api/auth/business-email/request",
                json=self._request_payload(challenge="x" * 45),
            )
            self.assertEqual(wrong_challenge.status_code, 400)

            sent_event.clear()
            second = self.client.post(
                "/api/auth/business-email/request",
                json=self._request_payload(challenge=first["challenge"]),
            )
            self.assertEqual(second.status_code, 200)
            self.assertTrue(sent_event.wait(timeout=2.0))
            self.assertEqual(len(codes), 2)

        old_verify = self.client.post(
            "/api/auth/business-email/verify",
            json={"email": second.json()["email"], "challenge": second.json()["challenge"], "code": codes[0]},
        )
        if codes[0] != codes[1]:
            self.assertEqual(old_verify.status_code, 400)

        new_verify = self.client.post(
            "/api/auth/business-email/verify",
            json={"email": second.json()["email"], "challenge": second.json()["challenge"], "code": codes[1]},
        )
        self.assertEqual(new_verify.status_code, 200)

    def test_verify_locks_on_fifth_failed_attempt_and_rejects_expired_code(self):
        codes = []
        sent_event = threading.Event()

        def fake_send(*, email, code, user_name=None, expires_in_minutes=None):
            codes.append(code)
            sent_event.set()
            return True

        with patch(
            "tdservice.app.services.business_email_verification_service.EmailService.send_verification_email",
            side_effect=fake_send,
        ):
            req = self.client.post("/api/auth/business-email/request", json=self._request_payload()).json()
            self.assertTrue(sent_event.wait(timeout=2.0))

        wrong_code = "000000" if codes[0] != "000000" else "ffffff"
        for i in range(4):
            res = self.client.post(
                "/api/auth/business-email/verify",
                json={"email": req["email"], "challenge": req["challenge"], "code": wrong_code},
            )
            self.assertEqual(res.status_code, 400, f"attempt {i + 1}")

        fifth = self.client.post(
            "/api/auth/business-email/verify",
            json={"email": req["email"], "challenge": req["challenge"], "code": wrong_code},
        )
        self.assertEqual(fifth.status_code, 429)

        blocked_right_code = self.client.post(
            "/api/auth/business-email/verify",
            json={"email": req["email"], "challenge": req["challenge"], "code": codes[0]},
        )
        self.assertEqual(blocked_right_code.status_code, 429)

        with self.SessionLocal() as db:
            row = db.query(BusinessEmailVerification).one()
            row.intentos_fallidos = 0
            row.code_expires_at = datetime.now() - timedelta(minutes=1)
            db.commit()

        expired = self.client.post(
            "/api/auth/business-email/verify",
            json={"email": req["email"], "challenge": req["challenge"], "code": codes[0]},
        )
        self.assertEqual(expired.status_code, 400)

    def test_complete_registration_invalid_signup_payload_returns_clean_422(self):
        _, _, proof = self._issue_and_verify()
        bad_payload = _build_signup_payload()
        del bad_payload["locales"][0]["direcciones"][0]["provincia_id"]
        res = self.client.post(
            "/api/auth/business-register",
            data={
                "email": "negocio@example.com",
                "verification_proof": proof,
                "signup_payload": json.dumps(bad_payload),
            },
        )
        self.assertEqual(res.status_code, 422, res.text)
        self.assertTrue(isinstance(res.json()["detail"], list))

    def test_complete_registration_rejects_mismatched_identity_fields(self):
        _, _, proof = self._issue_and_verify()

        mismatches = [
            ("otro@example.com", "ClaveSegura123!", "0991234567", True),
            ("negocio@example.com", "OtraClave123!", "0991234567", True),
            ("negocio@example.com", "ClaveSegura123!", "0990000000", True),
            ("negocio@example.com", "ClaveSegura123!", "0991234567", False),
        ]
        with patch(
            "tdservice.app.services.business_email_verification_service.SignupService.register_provider"
        ) as mock_register:
            for mail, pwd, phone, terms in mismatches:
                payload = _build_signup_payload(email=mail, password=pwd, phone=phone, terms=terms)
                res = self.client.post(
                    "/api/auth/business-register",
                    data={
                        "email": "negocio@example.com",
                        "verification_proof": proof,
                        "signup_payload": json.dumps(payload),
                    },
                )
                self.assertEqual(res.status_code, 400, res.text)
        mock_register.assert_not_called()

    def test_complete_registration_preserves_proof_on_signup_failure_then_consumes_on_201(self):
        _, _, proof = self._issue_and_verify()
        payload = _build_signup_payload()
        captured_docs = []

        def fake_register(db, signup_data, documentos):
            if len(captured_docs) == 0:
                captured_docs.append("failed-once")
                raise RUCAlreadyExistsError("RUC duplicado")
            captured_docs.append(documentos)
            return _fake_signup_response(signup_data.usuario.email)

        files = [
            ("documento_ruc", ("ruc.pdf", b"%PDF-1.4", "application/pdf")),
            ("documento_cedula_representante", ("selfie.png", b"\x89PNG", "image/png")),
            ("documento_cert_bancario", ("cert.pdf", b"%PDF-1.4", "application/pdf")),
            ("documento_nombramiento", ("nomb.pdf", b"%PDF-1.4", "application/pdf")),
            ("documento_fotos_establecimiento", ("foto1.jpg", b"\xff\xd8\xff", "image/jpeg")),
            ("documento_fotos_establecimiento", ("foto2.jpg", b"\xff\xd8\xff", "image/jpeg")),
        ]

        with patch(
            "tdservice.app.services.business_email_verification_service.SignupService.register_provider",
            side_effect=fake_register,
        ), patch("tdservice.app.services.business_registration_email.EmailService.send_plain_email") as send_email:
            failed = self.client.post(
                "/api/auth/business-register",
                data={
                    "email": "negocio@example.com",
                    "verification_proof": proof,
                    "signup_payload": json.dumps(payload),
                },
                files=files,
            )
            self.assertEqual(failed.status_code, 409)
            send_email.assert_not_called()

            with self.SessionLocal() as db:
                self.assertEqual(db.query(BusinessEmailVerification).count(), 1)

            created = self.client.post(
                "/api/auth/business-register",
                data={
                    "email": "negocio@example.com",
                    "verification_proof": proof,
                    "signup_payload": json.dumps(payload),
                },
                files=files,
            )
            self.assertEqual(created.status_code, 201, created.text)
            self.assertEqual(created.json()["usuario"]["id"], 77)
            self.assertEqual(created.json()["proveedor"]["id"], 44)

            docs_passed = captured_docs[-1]
            self.assertIn(TipoDocumentoEnum.RUC_DOC, docs_passed)
            self.assertIn(TipoDocumentoEnum.COPIA_CEDULA, docs_passed)
            self.assertIn(TipoDocumentoEnum.CERT_BANCARIO, docs_passed)
            self.assertIn(TipoDocumentoEnum.NOMBRAMIENTO_REPRESENTANTE, docs_passed)
            self.assertEqual(len(docs_passed[TipoDocumentoEnum.FOTOS_ESTABLECIMIENTO]), 2)

            replay = self.client.post(
                "/api/auth/business-register",
                data={
                    "email": "negocio@example.com",
                    "verification_proof": proof,
                    "signup_payload": json.dumps(payload),
                },
                files=files,
            )
            self.assertEqual(replay.status_code, 400)
            # SignupService now owns the transactional outbox; this mocked signup
            # must never trigger a non-durable background delivery in the router.
            send_email.assert_not_called()


TEST_POSTGRES_URL = os.getenv("TEST_POSTGRES_URL")


@unittest.skipUnless(
    TEST_POSTGRES_URL, "Configurar TEST_POSTGRES_URL para pruebas PostgreSQL locales"
)
class BusinessEmailPostgresConcurrencyTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        from pathlib import Path
        from uuid import uuid4
        from sqlalchemy import text
        from sqlalchemy.engine import make_url

        if make_url(TEST_POSTGRES_URL).host not in ("127.0.0.1", "localhost"):
            raise RuntimeError("Solo se permite PostgreSQL local en pruebas.")
        cls.schema = f"tb_bus_email_{uuid4().hex}"
        cls.admin = create_engine(TEST_POSTGRES_URL, isolation_level="AUTOCOMMIT")
        with cls.admin.connect() as conn:
            conn.execute(text(f"CREATE SCHEMA {cls.schema}"))
        cls.engine = create_engine(
            TEST_POSTGRES_URL,
            connect_args={
                "options": f"-c search_path={cls.schema} -c timezone=America/Guayaquil"
            },
        )
        with cls.engine.begin() as conn:
            conn.execute(
                text(
                    "CREATE TABLE usuarios (id SERIAL PRIMARY KEY, email VARCHAR(100) UNIQUE NOT NULL)"
                )
            )
            BusinessEmailVerification.__table__.create(conn)
        cls.SessionLocal = sessionmaker(
            bind=cls.engine, autocommit=False, autoflush=False
        )

    @classmethod
    def tearDownClass(cls):
        from sqlalchemy import text

        if hasattr(cls, "engine"):
            cls.engine.dispose()
        if hasattr(cls, "admin"):
            with cls.admin.connect() as conn:
                conn.execute(text(f"DROP SCHEMA IF EXISTS {cls.schema} CASCADE"))
            cls.admin.dispose()

    def test_concurrent_complete_registration_is_single_use_under_postgres_row_lock(self):
        from concurrent.futures import ThreadPoolExecutor
        import threading
        import time
        from fastapi import HTTPException
        from tdservice.app.schemas.request.business_email import (
            BusinessEmailRequestPayload,
            BusinessEmailVerifyRequest,
        )
        from tdservice.app.services.business_email_verification_service import (
            BusinessEmailVerificationService,
        )

        _buckets.clear()
        codes = []
        service = BusinessEmailVerificationService()
        payload = BusinessEmailRequestPayload(
            usuario={
                "email": "concurrent@example.com",
                "password": "ClaveSegura123!",
                "acepta_terminos": True,
                "acepta_uso_datos": True,
            },
            telefono="0991234567",
        )
        sent_event = threading.Event()

        def fake_send(*, email, code, user_name=None, expires_in_minutes=None):
            codes.append(code)
            sent_event.set()
            return True

        with patch(
            "tdservice.app.services.business_email_verification_service.EmailService.send_verification_email",
            side_effect=fake_send,
        ):
            with self.SessionLocal() as db:
                req_res = service.request_verification(db, payload, "127.0.0.10")
            self.assertTrue(sent_event.wait(timeout=2.0))

        with self.SessionLocal() as db:
            verify_res = service.verify_code(
                db,
                BusinessEmailVerifyRequest(
                    email=req_res.email,
                    challenge=req_res.challenge,
                    code=codes[0],
                ),
                "127.0.0.10",
            )

        signup_json = json.dumps(_build_signup_payload(email="concurrent@example.com"))
        barrier = threading.Barrier(2)
        calls = []

        def slow_register(db, signup_data, documentos):
            calls.append(signup_data.usuario.email)
            time.sleep(0.15)
            db.commit()
            return _fake_signup_response(signup_data.usuario.email)

        def worker():
            barrier.wait()
            with self.SessionLocal() as db:
                try:
                    service.complete_registration(
                        db=db,
                        email="concurrent@example.com",
                        verification_proof=verify_res.verification_proof,
                        signup_payload=signup_json,
                        documentos={},
                    )
                    return 201
                except HTTPException as exc:
                    return (exc.status_code, exc.detail)

        with patch(
            "tdservice.app.services.business_email_verification_service.SignupService.register_provider",
            side_effect=slow_register,
        ):
            with ThreadPoolExecutor(max_workers=2) as pool:
                results = [f.result() for f in [pool.submit(worker), pool.submit(worker)]]

        statuses = sorted(item if isinstance(item, int) else item[0] for item in results)
        self.assertEqual(statuses, [201, 400], f"results={results}")
        self.assertEqual(len(calls), 1)


if __name__ == "__main__":
    unittest.main()
