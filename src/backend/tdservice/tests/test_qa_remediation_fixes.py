import os
import unittest
from datetime import UTC, datetime, timedelta
from types import SimpleNamespace
from unittest.mock import patch

os.environ.setdefault("ENVIRONMENT", "test")
os.environ.setdefault("FIREBASE_ENABLED", "false")
os.environ.setdefault("SEED_ADMIN_ENABLED", "false")
os.environ.setdefault("BACKGROUND_WORKERS_ENABLED", "false")
os.environ.setdefault("DB_HOST", "127.0.0.1")
os.environ.setdefault("DB_PORT", "5432")
os.environ.setdefault("DB_NAME", "mi_app_db")
os.environ.setdefault("DB_USER", "admin")
os.environ.setdefault("DB_PASSWORD", "PostgresSecure123!")
os.environ.setdefault("ACCOUNTS_ENCRYPTION_KEY", "MDEyMzQ1Njc4OWFiY2RlZjAxMjM0NTY3ODlhYmNkZWY=")
os.environ.setdefault("ACCOUNTS_HMAC_KEY", "ZmVkY2JhOTg3NjU0MzIxMGZlZGNiYTk4NzY1NDMyMTA=")

from fastapi import FastAPI, status
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, text
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from tdservice.app.api.v1 import contact, cuentas, documents, health, seguridad
from tdservice.app.core.database import get_db
from tdservice.app.core.exception_handlers import EXCEPTION_STATUS_MAP, register_global_exception_handlers
from tdservice.app.core.exceptions import FileTooLargeError, LocationCoverageError
from tdservice.app.core.permissions import ROLES_INTERNOS, AccionCLAD, has_permission
from tdservice.app.core.security import get_current_user
from tdservice.app.models.Banco import Banco
from tdservice.app.models.Cliente import Cliente
from tdservice.app.models.Cuenta import Cuenta
from tdservice.app.models.Documento import Documento
from tdservice.app.models.PasswordReset import PasswordReset
from tdservice.app.models.Proveedor import Proveedor
from tdservice.app.models.Usuario import Usuario
from tdservice.app.models.enums import (
    EstadoBancoEnum,
    EstadoCuentaEnum,
    EstadoDocumentoEnum,
    EstadoProveedorEnum,
    EstadoUsuarioEnum,
    RolUsuarioEnum,
    TipoCuentaEnum,
    TipoDocumentoEnum,
)
from tdservice.app.utils.audit_log import record_audit_log
from tdservice.app.utils.location_validation import validate_ecuador_geography


def _make_memory_session():
    engine = create_engine(
        "sqlite:///:memory:",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    TestingSession = sessionmaker(autocommit=False, autoflush=False, bind=engine)
    db = TestingSession()
    db.execute(
        text(
            """
            CREATE TABLE usuarios (
                id INTEGER PRIMARY KEY,
                email VARCHAR(255)
            )
            """
        )
    )
    db.execute(
        text(
            """
            CREATE TABLE bancos (
                id INTEGER PRIMARY KEY,
                nombre VARCHAR(120),
                estado VARCHAR(30)
            )
            """
        )
    )
    db.execute(
        text(
            """
            CREATE TABLE mensajes_contacto (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                request_id VARCHAR(64) UNIQUE,
                asunto VARCHAR(150),
                nombre_negocio VARCHAR(120),
                nombre_completo VARCHAR(120),
                email VARCHAR(255),
                telefono VARCHAR(32),
                ip_address VARCHAR(64),
                email_enviado BOOLEAN DEFAULT 0,
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            )
            """
        )
    )
    db.execute(
        text(
            """
            CREATE TABLE log_actividad (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                usuario_id INTEGER,
                accion VARCHAR(100),
                tabla_afectada VARCHAR(50),
                registro_id INTEGER,
                ip_address VARCHAR(45),
                user_agent TEXT,
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            )
            """
        )
    )
    db.commit()
    return engine, TestingSession, db


class QaRemediationFixesTests(unittest.TestCase):
    def test_password_reset_timestamptz_and_utc_expiry(self):
        self.assertTrue(PasswordReset.__table__.c.expires_at.type.timezone)
        valid_reset = PasswordReset(
            usuario_id=1,
            code_hash="hash",
            expires_at=datetime.now(UTC) + timedelta(minutes=15),
        )
        expired_reset = PasswordReset(
            usuario_id=1,
            code_hash="hash",
            expires_at=datetime.now(UTC) - timedelta(seconds=1),
        )
        self.assertFalse(valid_reset.is_expired())
        self.assertTrue(expired_reset.is_expired())

    def test_file_too_large_mapped_to_413(self):
        self.assertEqual(
            EXCEPTION_STATUS_MAP[FileTooLargeError],
            status.HTTP_413_CONTENT_TOO_LARGE,
        )

    def test_location_validation_ecuador_and_province_bounds(self):
        validate_ecuador_geography(-2.9001, -79.0059, 1)  # Cuenca -> Azuay
        validate_ecuador_geography(-0.1807, -78.4678, 17)  # Quito -> Pichincha
        with self.assertRaises(LocationCoverageError):
            validate_ecuador_geography(-0.1807, -78.4678, 1)  # Quito en Azuay
        with self.assertRaises(LocationCoverageError):
            validate_ecuador_geography(40.7128, -74.0060, None)  # NYC

    def test_roles_marketing_and_contabilidad_clad(self):
        self.assertIn(RolUsuarioEnum.MARKETING, ROLES_INTERNOS)
        self.assertIn(RolUsuarioEnum.CONTABILIDAD, ROLES_INTERNOS)
        self.assertTrue(has_permission(RolUsuarioEnum.MARKETING, "crm", AccionCLAD.ACTUALIZAR))
        self.assertTrue(has_permission(RolUsuarioEnum.CONTABILIDAD, "pagos", AccionCLAD.ACTUALIZAR))
        self.assertTrue(has_permission(RolUsuarioEnum.ADMIN_SEGURIDAD, "bitacoras", AccionCLAD.LISTAR))
        self.assertTrue(has_permission(RolUsuarioEnum.ADMIN_PLATAFORMA, "mesa_ayuda", AccionCLAD.ACTUALIZAR))

    def test_health_endpoint_ok_and_503(self):
        _, _, db = _make_memory_session()
        db.execute(text("INSERT INTO bancos (id, nombre, estado) VALUES (1, 'Banco Austro', 'ACTIVO')"))
        db.commit()

        app = FastAPI()
        register_global_exception_handlers(app)
        app.include_router(health.router, prefix="/api")
        app.dependency_overrides[get_db] = lambda: db
        client = TestClient(app)

        res = client.get("/api/health")
        self.assertEqual(res.status_code, 200)
        body = res.json()
        self.assertTrue(body["ok"])
        self.assertEqual(body["bancos_activos"], 1)

        class BrokenDb:
            def execute(self, *_args, **_kwargs):
                raise RuntimeError("db down")

        app.dependency_overrides[get_db] = lambda: BrokenDb()
        err = client.get("/api/health")
        self.assertEqual(err.status_code, 503)

    def test_public_contact_persistence_and_idempotency(self):
        _, _, db = _make_memory_session()
        app = FastAPI()
        app.include_router(contact.router, prefix="/api")
        app.dependency_overrides[get_db] = lambda: db
        client = TestClient(app)

        bad = client.post(
            "/api/contact",
            json={
                "interest": "Info",
                "businessName": "Mi Tienda",
                "fullName": "Ana",
                "email": "no-es-correo",
                "phone": "12",
            },
        )
        self.assertEqual(bad.status_code, 422)

        with patch.object(contact.threading, "Thread"):
            ok1 = client.post(
                "/api/contact",
                json={
                    "interest": "Información general",
                    "businessName": "Bazar QA",
                    "fullName": "Juana Pérez",
                    "email": "juana@example.com",
                    "phone": "0991234567",
                    "requestId": "req-qa-1",
                },
            )
            ok2 = client.post(
                "/api/contact",
                json={
                    "interest": "Información general",
                    "businessName": "Bazar QA",
                    "fullName": "Juana Pérez",
                    "email": "juana@example.com",
                    "phone": "0991234567",
                    "requestId": "req-qa-1",
                },
            )
        self.assertEqual(ok1.status_code, 201)
        self.assertEqual(ok2.status_code, 201)
        self.assertEqual(ok1.json()["id"], ok2.json()["id"])
        cnt = db.execute(text("SELECT COUNT(*) FROM mensajes_contacto")).scalar()
        self.assertEqual(cnt, 1)

    def test_audit_logs_rbac_and_query(self):
        _, _, db = _make_memory_session()
        db.execute(text("INSERT INTO usuarios (id, email) VALUES (10, 'sec@tiendabolsillo.com')"))
        record_audit_log(
            db,
            usuario_id=10,
            accion="ADMIN_TEST_AUDIT",
            tabla_afectada="cuentas",
            registro_id=42,
            ip_address="127.0.0.1",
            user_agent="unittest",
        )
        db.commit()

        app = FastAPI()
        register_global_exception_handlers(app)
        app.include_router(seguridad.router, prefix="/api")
        app.dependency_overrides[get_db] = lambda: db

        proveedor_user = SimpleNamespace(
            id=2,
            roles=[SimpleNamespace(rol=RolUsuarioEnum.PROVEEDOR, activo=True)],
        )
        app.dependency_overrides[get_current_user] = lambda: proveedor_user
        client = TestClient(app)
        denied = client.get("/api/admin/audit-logs")
        self.assertEqual(denied.status_code, 403)

        sec_user = SimpleNamespace(
            id=10,
            roles=[SimpleNamespace(rol=RolUsuarioEnum.ADMIN_SEGURIDAD, activo=True)],
        )
        app.dependency_overrides[get_current_user] = lambda: sec_user
        allowed = client.get("/api/admin/audit-logs")
        self.assertEqual(allowed.status_code, 200)
        data = allowed.json()
        self.assertEqual(data["total"], 1)
        self.assertEqual(data["items"][0]["accion"], "ADMIN_TEST_AUDIT")
        self.assertEqual(data["items"][0]["usuario_email"], "sec@tiendabolsillo.com")

    def test_document_download_preserves_png_mime_and_cuentas_admin(self):
        engine, SessionLocal, cleanup_db = _make_memory_session()
        cleanup_db.execute(text("DROP TABLE IF EXISTS bancos"))
        cleanup_db.execute(text("DROP TABLE IF EXISTS usuarios"))
        cleanup_db.commit()
        cleanup_db.close()

        Usuario.__table__.create(bind=engine, checkfirst=True)
        Cliente.__table__.create(bind=engine, checkfirst=True)
        Proveedor.__table__.create(bind=engine, checkfirst=True)
        Banco.__table__.create(bind=engine, checkfirst=True)
        Cuenta.__table__.create(bind=engine, checkfirst=True)
        Documento.__table__.create(bind=engine, checkfirst=True)

        db = SessionLocal()
        try:
            owner = Usuario(
                email="prov_owner@example.com",
                password_hash="h",
                estado=EstadoUsuarioEnum.ACTIVO,
            )
            admin = Usuario(
                email="soporte@tiendabolsillo.com",
                password_hash="h",
                estado=EstadoUsuarioEnum.ACTIVO,
            )
            banco = Banco(
                nombre_banco="Banco Pichincha",
                codigo_banco="0010",
                estado=EstadoBancoEnum.ACTIVO,
            )
            db.add_all([owner, admin, banco])
            db.flush()

            prov = Proveedor(
                usuario_id=owner.id,
                codigo_proveedor="PRV-QA-1",
                estado=EstadoProveedorEnum.ACTIVO,
            )
            db.add(prov)
            db.flush()

            doc = Documento(
                proveedor_id=prov.id,
                tipo_documento=TipoDocumentoEnum.CERT_BANCARIO,
                nombre_archivo="cert.png",
                contenido_pdf=b"\x89PNG\r\n\x1a\nfake-png",
                mime_type="image/png",
                orden=1,
                estado=EstadoDocumentoEnum.PENDIENTE,
            )
            cuenta_pend = Cuenta(
                usuario_id=owner.id,
                banco_id=banco.id,
                numero_cuenta="2200123456",
                tipo_cuenta=TipoCuentaEnum.AHORROS,
                nombre_titular="Titular QA",
                ci_ruc="0102030405",
                email="prov_owner@example.com",
                estado=EstadoCuentaEnum.PENDIENTE_VERIFICACION,
            )
            db.add_all([doc, cuenta_pend])
            db.commit()
            db.refresh(doc)
            db.refresh(cuenta_pend)

            app = FastAPI()
            register_global_exception_handlers(app)
            app.include_router(documents.router, prefix="/api")
            app.include_router(cuentas.router, prefix="/api")
            app.dependency_overrides[get_db] = lambda: db

            owner_principal = SimpleNamespace(
                id=owner.id,
                roles=[SimpleNamespace(rol=RolUsuarioEnum.PROVEEDOR, activo=True)],
                proveedor_operado=prov,
            )
            app.dependency_overrides[get_current_user] = lambda: owner_principal
            client = TestClient(app)

            dl = client.get(f"/api/documents/me/{doc.id}/download")
            self.assertEqual(dl.status_code, 200)
            self.assertEqual(dl.headers["content-type"], "image/png")

            # Sin incluir_pendientes, la cuenta PENDIENTE_VERIFICACION queda oculta
            no_pending = client.get(f"/api/cuentas/proveedor/{prov.id}")
            self.assertEqual(no_pending.status_code, 200)
            self.assertEqual(len(no_pending.json()), 0)

            admin_principal = SimpleNamespace(
                id=admin.id,
                roles=[SimpleNamespace(rol=RolUsuarioEnum.SOPORTE_VENTAS, activo=True)],
                proveedor_operado=None,
            )
            app.dependency_overrides[get_current_user] = lambda: admin_principal
            with_pending = client.get(
                f"/api/cuentas/proveedor/{prov.id}?incluir_pendientes=true"
            )
            self.assertEqual(with_pending.status_code, 200)
            self.assertEqual(len(with_pending.json()), 1)
            self.assertEqual(with_pending.json()[0]["estado"], "PENDIENTE_VERIFICACION")

            patched = client.patch(
                f"/api/cuentas/{cuenta_pend.id}",
                json={
                    "banco_id": banco.id,
                    "numero_cuenta": "2200123456",
                    "tipo_cuenta": "AHORROS",
                    "nombre_titular": "Titular Editado",
                    "ci_ruc": "0102030405",
                    "email": "editado@example.com",
                },
            )
            self.assertEqual(patched.status_code, 200)
            self.assertEqual(patched.json()["nombre_titular"], "Titular Editado")

            deleted = client.delete(f"/api/cuentas/{cuenta_pend.id}")
            self.assertEqual(deleted.status_code, 204)
        finally:
            db.close()


if __name__ == "__main__":
    unittest.main()
