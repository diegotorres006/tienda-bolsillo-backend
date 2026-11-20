import json
import os
import unittest
from datetime import datetime, timedelta
from unittest.mock import Mock, patch

os.environ.setdefault("ENVIRONMENT", "test")
os.environ.setdefault("FIREBASE_ENABLED", "false")
os.environ.setdefault("SEED_ADMIN_ENABLED", "false")
os.environ.setdefault("BACKGROUND_WORKERS_ENABLED", "false")
os.environ.setdefault("JWT_SECRET_KEY", "unit-test-secret-key-not-for-prod-123456")
os.environ.setdefault("ACCOUNTS_ENCRYPTION_KEY", "test-accounts-encryption-key-32-bytes")
os.environ.setdefault("ACCOUNTS_HMAC_KEY", "test-accounts-hmac-key-32-bytes")
os.environ.setdefault("DB_HOST", "127.0.0.1")
os.environ.setdefault("DB_PORT", "5432")
os.environ.setdefault("DB_NAME", "mi_app_db")
os.environ.setdefault("DB_USER", "admin")
os.environ.setdefault("DB_PASSWORD", "PostgresSecure123!")

from sqlalchemy import create_engine, text
from sqlalchemy.orm import Session

import test_business_email_verification  # noqa: F401
from tdservice.app.models.Notificacion import TipoNotificacion
from tdservice.app.services.business_email_outbox import (
    dispatch_business_emails,
    enqueue_business_email,
    retry_business_email,
)
from tdservice.app.services.subscription_notifications import (
    dispatch_post_commit_push,
    queue_payment_confirmed_notification,
    queue_payment_pending_notification,
    queue_payment_status_notification,
)
from tdservice.app.utils.subscription_alerts import (
    create_subscription_reminders,
    process_subscription_reminders,
)

NOW = datetime(2026, 11, 17, 10, 0, 0)


def _create_sqlite_full_schema():
    engine = create_engine("sqlite://")
    with engine.begin() as db:
        for ddl in (
            """
            CREATE TABLE usuarios (
                id INTEGER PRIMARY KEY,
                email VARCHAR(100) NOT NULL UNIQUE,
                password_hash VARCHAR(255) NOT NULL DEFAULT 'hash',
                numero_dactilar VARCHAR(50),
                cuenta_concurrente BOOLEAN NOT NULL DEFAULT 0,
                max_dispositivos_concurrentes INTEGER NOT NULL DEFAULT 3,
                acepta_terminos BOOLEAN NOT NULL DEFAULT 1,
                acepta_uso_datos BOOLEAN NOT NULL DEFAULT 1,
                fecha_aceptacion_terminos TIMESTAMP,
                fecha_aceptacion_datos TIMESTAMP,
                ultimo_acceso TIMESTAMP,
                bloqueado_hasta TIMESTAMP,
                fecha_suspension TIMESTAMP,
                estado VARCHAR(30) NOT NULL,
                created_at TIMESTAMP,
                updated_at TIMESTAMP,
                fcm_token VARCHAR(512),
                current_platform VARCHAR(32),
                email_verification_code VARCHAR(6),
                code_expires_at TIMESTAMP,
                email_verified BOOLEAN NOT NULL DEFAULT 1,
                intentos_verificacion_email INTEGER NOT NULL DEFAULT 0,
                recordatorios_cliente_activos BOOLEAN NOT NULL DEFAULT 1,
                recordatorios_proveedor_activos BOOLEAN NOT NULL DEFAULT 1,
                local_operado_id INTEGER
            )
            """,
            """
            CREATE TABLE proveedores (
                id INTEGER PRIMARY KEY,
                usuario_id INTEGER NOT NULL UNIQUE,
                tipo_persona VARCHAR(20),
                ruc VARCHAR(13),
                cedula VARCHAR(10),
                codigo_proveedor VARCHAR(20) NOT NULL,
                nombre_comercial VARCHAR(255),
                razon_social VARCHAR(255),
                pedidos_no_confirmados INTEGER NOT NULL DEFAULT 0,
                acepta_pedidos_automaticamente BOOLEAN NOT NULL DEFAULT 1,
                primer_nombre_representante VARCHAR(30),
                segundo_nombre_representante VARCHAR(30),
                apellido_paterno_representante VARCHAR(30),
                apellido_materno_representante VARCHAR(30),
                fecha_nacimiento_representante DATE,
                sexo_representante VARCHAR(20),
                fecha_inicio_actividad_comercial DATE,
                vendedor_asignado VARCHAR(100),
                fecha_verificacion TIMESTAMP,
                verificado_por INTEGER,
                estado VARCHAR(30) NOT NULL,
                foto_perfil_id TEXT,
                created_at TIMESTAMP,
                updated_at TIMESTAMP
            )
            """,
            """
            CREATE TABLE locales_proveedor (
                id INTEGER PRIMARY KEY,
                proveedor_id INTEGER NOT NULL,
                matriz_id INTEGER,
                tipo_local VARCHAR(30) NOT NULL DEFAULT 'MATRIZ',
                codigo_local VARCHAR(20) NOT NULL,
                nombre_local VARCHAR(100),
                activo_recibir_solicitudes BOOLEAN NOT NULL DEFAULT 1,
                estado VARCHAR(30) NOT NULL,
                created_at TIMESTAMP,
                updated_at TIMESTAMP
            )
            """,
            """
            CREATE TABLE planes (
                id INTEGER PRIMARY KEY,
                tipo VARCHAR(50) NOT NULL,
                nombre VARCHAR(100) NOT NULL,
                descripcion VARCHAR(255),
                precio NUMERIC(10, 2) NOT NULL DEFAULT 0,
                duracion_dias INTEGER,
                dias_prueba_gratis INTEGER NOT NULL DEFAULT 0,
                is_active BOOLEAN NOT NULL DEFAULT 1,
                created_at TIMESTAMP,
                updated_at TIMESTAMP
            )
            """,
            """
            CREATE TABLE suscripciones (
                id INTEGER PRIMARY KEY,
                proveedor_id INTEGER NOT NULL,
                local_id INTEGER NOT NULL UNIQUE,
                plan_id INTEGER NOT NULL,
                estado VARCHAR(50) NOT NULL,
                fecha_inicio TIMESTAMP,
                fecha_vencimiento TIMESTAMP,
                renovacion_automatica BOOLEAN DEFAULT 0,
                created_at TIMESTAMP,
                updated_at TIMESTAMP
            )
            """,
            """
            CREATE TABLE historial_pagos (
                id INTEGER PRIMARY KEY,
                suscripcion_id INTEGER NOT NULL,
                plan_id INTEGER,
                duracion_dias INTEGER,
                bono_dias INTEGER DEFAULT 0,
                fecha_inicio_periodo_pagado TIMESTAMP,
                fecha_fin_cobertura TIMESTAMP,
                transaccion_id_deuna VARCHAR(100) UNIQUE,
                monto NUMERIC(10, 2) NOT NULL,
                moneda VARCHAR(3) DEFAULT 'USD',
                estado_pago VARCHAR(50) NOT NULL,
                deeplink VARCHAR(255),
                created_at TIMESTAMP,
                updated_at TIMESTAMP
            )
            """,
            """
            CREATE TABLE avisos_suscripcion (
                suscripcion_id INTEGER NOT NULL,
                fecha_vencimiento TIMESTAMP NOT NULL,
                umbral INTEGER NOT NULL,
                PRIMARY KEY (suscripcion_id, fecha_vencimiento, umbral)
            )
            """,
            """
            CREATE TABLE notificaciones (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                usuario_id INTEGER NOT NULL,
                title VARCHAR(255) NOT NULL,
                body TEXT NOT NULL,
                type VARCHAR(50) NOT NULL,
                data JSON,
                target_route VARCHAR(500),
                is_read BOOLEAN NOT NULL DEFAULT 0,
                es_finalizada BOOLEAN NOT NULL DEFAULT 0,
                created_at TIMESTAMP
            )
            """,
            """
            CREATE TABLE solicitudes_actualizacion_identidad (
                id INTEGER PRIMARY KEY
            )
            """,
            """
            CREATE TABLE business_email_outbox (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                event_key VARCHAR(64) NOT NULL UNIQUE,
                usuario_id INTEGER NOT NULL,
                recipient VARCHAR(100) NOT NULL,
                event VARCHAR(40) NOT NULL,
                solicitud_id INTEGER,
                suscripcion_id INTEGER,
                local_id INTEGER,
                fecha_vencimiento TIMESTAMP,
                umbral INTEGER,
                periodo VARCHAR(20),
                revision VARCHAR(100) NOT NULL,
                details JSON NOT NULL DEFAULT '[]',
                status VARCHAR(20) NOT NULL DEFAULT 'pending',
                attempts JSON NOT NULL DEFAULT '[]',
                next_attempt_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
                provider_id VARCHAR(200),
                created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
                updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
            )
            """,
        ):
            db.execute(text(ddl))
    return engine


def _seed_sample_data(engine):
    exp = NOW + timedelta(days=10)
    paid_end = NOW + timedelta(days=30)
    with engine.begin() as db:
        db.execute(
            text(
                "INSERT INTO usuarios (id, email, estado, email_verified) VALUES "
                "(10, 'dueno@example.invalid', 'ACTIVO', 1), "
                "(20, 'otro@example.invalid', 'ACTIVO', 1)"
            )
        )
        db.execute(
            text(
                "INSERT INTO proveedores (id, usuario_id, codigo_proveedor, nombre_comercial, razon_social, estado) VALUES "
                "(1, 10, 'PROV-1', 'Panaderia Sol', 'Panaderia Sol S.A.', 'ACTIVO'), "
                "(2, 20, 'PROV-2', 'Otro Negocio', 'Otro S.A.', 'ACTIVO')"
            )
        )
        db.execute(
            text(
                "INSERT INTO locales_proveedor (id, proveedor_id, tipo_local, codigo_local, nombre_local, estado) VALUES "
                "(100, 1, 'MATRIZ', 'LOC-100', 'Matriz Centro', 'ACTIVO'), "
                "(200, 2, 'MATRIZ', 'LOC-200', 'Local Ajeno', 'ACTIVO')"
            )
        )
        db.execute(
            text(
                "INSERT INTO planes (id, tipo, nombre, precio, duracion_dias) VALUES "
                "(1, 'FREEMIUM', 'Freemium', 0.00, NULL), "
                "(2, 'PREMIUM_MENSUAL', 'Premium Mensual', 4.99, 30)"
            )
        )
        db.execute(
            text(
                "INSERT INTO suscripciones (id, proveedor_id, local_id, plan_id, estado, fecha_inicio, fecha_vencimiento) "
                "VALUES (1000, 1, 100, 1, 'ACTIVA', :start, :exp), (2000, 2, 200, 2, 'ACTIVA', :start, :exp2)"
            ),
            {"start": NOW - timedelta(days=35), "exp": exp, "exp2": paid_end},
        )
        db.execute(
            text(
                "INSERT INTO historial_pagos (id, suscripcion_id, plan_id, duracion_dias, bono_dias, fecha_inicio_periodo_pagado, fecha_fin_cobertura, transaccion_id_deuna, monto, estado_pago) "
                "VALUES (501, 1000, 2, 30, 45, :start, :paid_end, 'SUB-100-AABBCCDD', 5.74, 'APPROVED'), "
                "(502, 1000, 2, 30, 0, NULL, NULL, 'SUB-100-PENDING1', 5.74, 'PENDING')"
            ),
            {"start": NOW, "paid_end": paid_end},
        )


class SubscriptionNotificationsUnitTests(unittest.TestCase):
    def setUp(self):
        self.engine = _create_sqlite_full_schema()
        _seed_sample_data(self.engine)

    def tearDown(self):
        self.engine.dispose()

    def test_enqueue_validation_rejects_unconfirmed_or_foreign_subscription_events(self):
        with Session(self.engine) as db:
            with self.assertRaises(ValueError):
                enqueue_business_email(db, 10, "dueno@example.invalid", "payment_confirmed", payment_id=502)
            with self.assertRaises(ValueError):
                enqueue_business_email(db, 20, "otro@example.invalid", "payment_confirmed", payment_id=501)
            with self.assertRaises(ValueError):
                enqueue_business_email(db, 10, "dueno@example.invalid", "payment_pending", payment_id=501)
            with self.assertRaisesRegex(ValueError, "todav.a no tiene reglas de env.o habilitadas"):
                enqueue_business_email(db, 10, "dueno@example.invalid", "renewal_10_days")
            with self.assertRaises(ValueError):
                enqueue_business_email(db, 10, "dueno@example.invalid", "payment_confirmed", 99)

    def test_payment_confirmed_and_pending_queue_email_and_in_app_without_duplicates(self):
        with Session(self.engine) as db:
            payload_first = queue_payment_confirmed_notification(db, 501)
            db.commit()
            self.assertIsNotNone(payload_first)
            self.assertEqual(payload_first["usuario_id"], 10)
            self.assertEqual(payload_first["notif_type"], TipoNotificacion.SUBSCRIPTION_PAYMENT_CONFIRMED.value)

            enqueue_business_email(db, 10, "dueno@example.invalid", "payment_confirmed", payment_id=501)
            queue_payment_pending_notification(db, 502)
            db.commit()

            outbox = db.execute(
                text("SELECT event, recipient, details, status FROM business_email_outbox ORDER BY id")
            ).mappings().all()
            self.assertEqual([r["event"] for r in outbox], ["payment_confirmed", "payment_pending"])
            details0 = json.loads(outbox[0]["details"]) if isinstance(outbox[0]["details"], str) else outbox[0]["details"]
            self.assertIn(["Referencia", "SUB-100-AABBCCDD"], details0)
            self.assertIn(["Bono aplicado", "45 días adicionales"], details0)

            notifs = db.execute(
                text("SELECT title, body, type, target_route FROM notificaciones ORDER BY id")
            ).mappings().all()
            self.assertEqual(len(notifs), 1)
            self.assertEqual(notifs[0]["type"], "SUBSCRIPTION_PAYMENT_CONFIRMED")
            self.assertEqual(notifs[0]["target_route"], "/subscription")
            self.assertIn("Matriz Centro", notifs[0]["body"])

    def test_in_app_reminders_use_existing_thresholds_without_enqueuing_email(self):
        with Session(self.engine) as db, db.begin():
            count, payloads = process_subscription_reminders(db, NOW)
            self.assertEqual(count, 1)
            self.assertEqual(len(payloads), 1)
            self.assertEqual(create_subscription_reminders(db, NOW), 0)
            self.assertEqual(create_subscription_reminders(db, NOW + timedelta(days=5)), 1)
            self.assertEqual(create_subscription_reminders(db, NOW + timedelta(days=7)), 1)
            self.assertEqual(create_subscription_reminders(db, NOW + timedelta(days=9)), 1)
            self.assertEqual(create_subscription_reminders(db, NOW + timedelta(days=10)), 1)

            events = db.execute(
                text("SELECT event FROM business_email_outbox ORDER BY id")
            ).scalars().all()
            self.assertEqual(events, [])
            notif_count = db.execute(
                text("SELECT COUNT(*) FROM notificaciones WHERE usuario_id = 10")
            ).scalar_one()
            self.assertGreaterEqual(notif_count, 4)

    def _run_reminder_worker(self, now=NOW):
        from tdservice.app.jobs import subscription_reminders_job as worker

        with patch.object(worker, "SessionLocal", side_effect=lambda: Session(self.engine)), \
             patch.object(worker, "subscription_schema_ready", return_value=True), \
             patch.object(worker, "process_subscription_reminders", side_effect=lambda db: process_subscription_reminders(db, now)), \
             patch("tdservice.app.services.subscription_email_reminders.business_now", return_value=now), \
             patch.object(worker, "dispatch_post_commit_push") as push:
            worker._process_reminders()
        return push.call_args.args[0]

    def test_worker_does_not_enqueue_or_dispatch_when_schema_is_not_ready(self):
        from tdservice.app.jobs import subscription_reminders_job as worker

        with patch.object(worker, "SessionLocal", side_effect=lambda: Session(self.engine)), \
             patch.object(worker, "subscription_schema_ready", return_value=False, create=True), \
             patch.object(worker, "process_subscription_reminders", return_value=(0, [])) as in_app, \
             patch("tdservice.app.services.subscription_email_reminders.create_subscription_email_reminders", return_value=0) as email, \
             patch.object(worker, "dispatch_post_commit_push") as push:
            self.assertEqual(worker._process_reminders(), 0)
        in_app.assert_not_called()
        email.assert_not_called()
        push.assert_not_called()

    def test_worker_emails_trial_and_paid_once_without_losing_in_app_or_push(self):
        with self.engine.begin() as db:
            db.execute(text("UPDATE suscripciones SET fecha_vencimiento=:expires WHERE id=2000"),
                       {"expires": NOW + timedelta(days=10)})
        push = self._run_reminder_worker()
        self.assertEqual([(p["usuario_id"], p["notif_type"]) for p in push], [
            (10, "SUBSCRIPTION_EXPIRATION_REMINDER"), (20, "SUBSCRIPTION_EXPIRATION_REMINDER"),
        ])
        self.assertEqual(self._run_reminder_worker(), [])

        with patch("tdservice.app.services.business_email_outbox.SessionLocal", side_effect=lambda: Session(self.engine)), \
             patch("tdservice.app.services.subscription_email_reminders.business_now", return_value=NOW), \
             patch("tdservice.app.services.email_service.EmailService.send_plain_email", return_value=True) as sender:
            dispatch_business_emails()
        with self.engine.connect() as db:
            self.assertEqual(db.execute(text("SELECT event, local_id, status FROM business_email_outbox ORDER BY id")).all(), [
                ("trial_10_days", 100, "sent"), ("renewal_10_days", 200, "sent"),
            ])
            self.assertEqual(db.execute(text("SELECT usuario_id, type FROM notificaciones ORDER BY id")).all(), [
                (10, "SUBSCRIPTION_EXPIRATION_REMINDER"), (20, "SUBSCRIPTION_EXPIRATION_REMINDER"),
            ])
        self.assertEqual(sender.call_count, 2)

    def test_worker_keeps_day_nine_push_but_does_not_queue_a_late_email(self):
        push = self._run_reminder_worker(NOW + timedelta(days=1))
        self.assertEqual([(p["usuario_id"], p["notif_type"]) for p in push], [(10, "SUBSCRIPTION_EXPIRATION_REMINDER")])
        with self.engine.connect() as db:
            self.assertEqual(db.execute(text("SELECT event FROM business_email_outbox")).all(), [])
            self.assertEqual(db.execute(text("SELECT usuario_id, type FROM notificaciones")).all(), [
                (10, "SUBSCRIPTION_EXPIRATION_REMINDER"),
            ])

    def test_dispatch_discards_cancelled_and_legacy_reminders_without_losing_history(self):
        self._run_reminder_worker()
        with self.engine.begin() as db:
            db.execute(text("UPDATE suscripciones SET estado='CANCELADA' WHERE id=1000"))
            db.execute(text("""
                INSERT INTO business_email_outbox(event_key, usuario_id, recipient, event, revision, attempts)
                VALUES (:key, 10, 'dueno@example.invalid', 'renewal_5_days', 'initial', :attempts)
            """), {"key": "a" * 64, "attempts": json.dumps([{"outcome": "safe_retry"}])})
        with patch("tdservice.app.services.business_email_outbox.SessionLocal", side_effect=lambda: Session(self.engine)), \
             patch("tdservice.app.services.subscription_email_reminders.business_now", return_value=NOW), \
             patch("tdservice.app.services.email_service.EmailService.send_plain_email", return_value=True) as sender:
            dispatch_business_emails()
        self.assertEqual(sender.call_count, 0)
        with self.engine.connect() as db:
            rows = db.execute(text("SELECT event, status, attempts FROM business_email_outbox ORDER BY id")).all()
        self.assertEqual([(event, status, [a["outcome"] for a in json.loads(attempts)]) for event, status, attempts in rows], [
            ("trial_10_days", "failed", ["started", "obsolete"]),
            ("renewal_5_days", "failed", ["safe_retry", "started", "obsolete"]),
        ])

    def test_manual_retry_rejects_legacy_reminder_without_mutation(self):
        from fastapi import HTTPException

        with self.engine.begin() as db:
            notice_id = db.execute(text("""
                INSERT INTO business_email_outbox(event_key, usuario_id, recipient, event, revision, status, attempts)
                VALUES (:key, 10, 'dueno@example.invalid', 'renewal_5_days', 'initial', 'failed', :attempts)
                RETURNING id
            """), {"key": "b" * 64, "attempts": json.dumps([{"outcome": "obsolete"}])}).scalar_one()
        snapshot = text("SELECT status, attempts, next_attempt_at, updated_at FROM business_email_outbox WHERE id=:id")
        with Session(self.engine) as db:
            before = db.execute(snapshot, {"id": notice_id}).one()
            with self.assertRaises(HTTPException) as caught:
                retry_business_email(db, notice_id, 10, reason="Verificación administrativa")
            self.assertEqual(caught.exception.status_code, 409)
            self.assertEqual(db.execute(snapshot, {"id": notice_id}).one(), before)

    def test_status_notification_and_post_commit_push_handle_rejections_and_safe_dispatch(self):
        with Session(self.engine) as db:
            payload = queue_payment_status_notification(db, 502, "REJECTED", reason="Comprobante ilegible")
            db.commit()
            self.assertIsNotNone(payload)
            row = db.execute(
                text("SELECT type, body, target_route FROM notificaciones ORDER BY id DESC LIMIT 1")
            ).mappings().one()
            self.assertEqual(row["type"], "SUBSCRIPTION_PAYMENT_REJECTED")
            self.assertEqual(row["target_route"], "/subscription")
            self.assertIn("Comprobante ilegible", row["body"])

        fake_rt = Mock()
        fake_fcm = Mock()
        with patch("tdservice.app.services.subscription_notifications.SessionLocal", return_value=Session(self.engine)), \
             patch("tdservice.app.services.realtime_service.RealtimeService", return_value=fake_rt), \
             patch("tdservice.app.services.notification_fcm_service.NotificationService", return_value=fake_fcm):
            dispatch_post_commit_push(payload)
        fake_rt.notificacion_nueva.assert_called_once_with(10, "SUBSCRIPTION_PAYMENT_REJECTED")
        fake_fcm.send_to_user.assert_called_once()

    def test_dispatch_business_emails_renders_and_sends_payment_and_renewal_links(self):
        from tdservice.app.core import database as core_db
        from tdservice.app.core.email_config import email_config

        with Session(self.engine) as db:
            queue_payment_confirmed_notification(db, 501)
            db.commit()
        self._run_reminder_worker()

        sent_payloads = []

        def fake_post(url, **kwargs):
            sent_payloads.append(kwargs["json"])
            return Mock(status_code=200, json=lambda: {"data": {"succeeded": 1, "email_id": f"msg-{len(sent_payloads)}"}})

        with patch("tdservice.app.services.business_email_outbox.SessionLocal", side_effect=lambda: Session(self.engine)), \
             patch.object(core_db, "SessionLocal", side_effect=lambda: Session(self.engine)), \
             patch("tdservice.app.services.subscription_email_reminders.business_now", return_value=NOW), \
             patch.object(email_config, "smtp_email_api_key", "api-" + "a" * 32), \
             patch.object(email_config, "smtp_email_from", "no-responder@tiendabolsillo.com"), \
             patch.object(email_config, "smtp_email_from_name", "Tienda Bolsillo"), \
             patch.dict(os.environ, {"ENVIRONMENT": "local", "BUSINESS_PORTAL_URL": "http://localhost:3000"}), \
             patch("requests.post", side_effect=fake_post):
            dispatch_business_emails(limit=10)

        self.assertEqual(len(sent_payloads), 2)
        self.assertIn("Confirmamos tu pago", sent_payloads[0]["subject"])
        self.assertIn("SUB-100-AABBCCDD", sent_payloads[0]["text_body"])
        self.assertIn("/#aviso/", sent_payloads[0]["text_body"])
        self.assertTrue(any(w in sent_payloads[1]["subject"].lower() for w in ["vence", "renovaci"]))
        self.assertIn("Matriz Centro", sent_payloads[1]["text_body"])

        with Session(self.engine) as db:
            statuses = db.execute(text("SELECT status FROM business_email_outbox ORDER BY id")).scalars().all()
            self.assertEqual(statuses, ["sent", "sent"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
