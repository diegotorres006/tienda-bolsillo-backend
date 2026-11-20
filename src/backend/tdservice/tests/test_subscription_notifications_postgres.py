"""Run on a disposable PostgreSQL clone named tb_subs_notif_*. Never on VPN/production."""
import asyncio
import os
import re
import unittest
from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime, timedelta
from threading import Barrier, Event
from unittest.mock import Mock, patch
from uuid import uuid4

ENABLED = os.getenv("DB_NAME", "").startswith("tb_subs_notif_") and os.getenv("DB_HOST") in ("127.0.0.1", "localhost")


@unittest.skipUnless(ENABLED, "Requires disposable local tb_subs_notif_* PostgreSQL clone")
class SubscriptionNotificationsPostgresTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        from fastapi.testclient import TestClient
        from tdservice import app
        from tdservice.app.core.database import SessionLocal

        cls.Session = SessionLocal
        cls.client = TestClient(app, raise_server_exceptions=False)

    def setUp(self):
        from tdservice.app.core.security import create_access_token
        from tdservice.app.models import LocalProveedor, Proveedor, Usuario, UsuarioRol
        from tdservice.app.models.enums import EstadoLocalEnum, EstadoUsuarioEnum, RolUsuarioEnum, TipoLocalEnum
        from tdservice.app.models.Suscripcion import Plan

        run = uuid4().hex[:10]
        self.uid = []
        self.headers = []
        with self.Session() as db:
            for i in range(3):
                u = Usuario(
                    email=f"subs.{run}.{i}@example.invalid",
                    password_hash="unusable-test-hash",
                    estado=EstadoUsuarioEnum.ACTIVO,
                    email_verified=True,
                )
                role = RolUsuarioEnum.CONTABILIDAD if i == 0 else RolUsuarioEnum.PROVEEDOR
                u.roles = [UsuarioRol(rol=role, activo=True)]
                db.add(u)
                db.flush()
                self.uid.append(u.id)
                self.headers.append({"Authorization": "Bearer " + create_access_token({"sub": str(u.id)})})
            self.owner_email = f"subs.{run}.1@example.invalid"

            prov = Proveedor(
                usuario_id=self.uid[1],
                codigo_proveedor=f"QAS-{run}-1",
                nombre_comercial=f"Comercio Subs {run}",
                razon_social=f"Comercio Subs {run} S.A.",
            )
            other_prov = Proveedor(
                usuario_id=self.uid[2],
                codigo_proveedor=f"QAS-{run}-2",
                nombre_comercial=f"Ajeno Subs {run}",
                razon_social=f"Ajeno Subs {run} S.A.",
            )
            db.add_all([prov, other_prov])
            db.flush()
            self.pid = prov.id

            matriz = LocalProveedor(
                proveedor_id=prov.id,
                tipo_local=TipoLocalEnum.MATRIZ,
                codigo_local=f"MAT-{run}"[:20],
                nombre_local="Matriz Norte",
                estado=EstadoLocalEnum.ACTIVO,
            )
            sucursal = LocalProveedor(
                proveedor_id=prov.id,
                tipo_local=TipoLocalEnum.SUCURSAL,
                codigo_local=f"SUC-{run}"[:20],
                nombre_local="Sucursal Sur",
                estado=EstadoLocalEnum.ACTIVO,
            )
            db.add_all([matriz, sucursal])
            db.flush()
            self.local_matriz = matriz.id
            self.local_sucursal = sucursal.id
            self.plan_mensual_id = db.query(Plan.id).filter(Plan.tipo == "PREMIUM_MENSUAL").scalar()
            db.commit()

    def _checkout_and_verify_deuna(self, local_id: int):
        from tdservice.app.services.deuna_service import DeunaService

        class FakeDeuna(DeunaService):
            def __init__(self):
                pass

            async def request_payment(self, **kwargs):
                return {"deeplink": "https://pagos.deunaapp.com/pay/test"}

            async def verify_payment(self, **kwargs):
                return {"status": "APPROVED"}

        with patch("tdservice.app.api.v1.pagos.DeunaService", FakeDeuna):
            c = self.client.post(
                "/api/pagos/checkout",
                headers=self.headers[1],
                json={"plan_id": self.plan_mensual_id, "local_id": local_id},
            )
            self.assertEqual(c.status_code, 200, c.text)
            tx = c.json()["transaction_id"]
            v1 = self.client.post("/api/pagos/verify", headers=self.headers[1], json={"transaction_ref": tx})
            self.assertEqual(v1.status_code, 200, v1.text)
            self.assertTrue(v1.json()["suscripcion_activada"])
            # Reintentos concurrentes de /verify no deben duplicar correo ni notificación.
            with ThreadPoolExecutor(max_workers=2) as pool:
                retries = list(
                    pool.map(
                        lambda _: self.client.post(
                            "/api/pagos/verify",
                            headers=self.headers[1],
                            json={"transaction_ref": tx},
                        ),
                        range(2),
                    )
                )
            for r in retries:
                self.assertEqual(r.status_code, 200, r.text)
            return tx

    def test_deuna_verify_releases_database_while_waiting_and_applies_only_once(self):
        from sqlalchemy import select
        from tdservice.app.models.BusinessEmailOutbox import BusinessEmailOutbox
        from tdservice.app.models.Notificacion import Notificacion
        from tdservice.app.models.PagoDeuna import PagoDeuna
        from tdservice.app.services.deuna_service import DeunaService

        first_entered, both_entered, release = Event(), Event(), Event()
        provider_calls = Barrier(2, action=both_entered.set, timeout=8)

        class FakeDeuna(DeunaService):
            def __init__(self):
                pass

            async def request_payment(self, **kwargs):
                return {"deeplink": "https://pagos.deunaapp.com/pay/test"}

            async def verify_payment(self, **kwargs):
                first_entered.set()
                await asyncio.to_thread(provider_calls.wait)
                if not await asyncio.to_thread(release.wait, 8):
                    raise TimeoutError("QA did not release the provider")
                return {"status": "APPROVED"}

        with patch("tdservice.app.api.v1.pagos.DeunaService", FakeDeuna):
            checkout = self.client.post("/api/pagos/checkout", headers=self.headers[1],
                                        json={"plan_id": self.plan_mensual_id, "local_id": self.local_matriz})
            self.assertEqual(checkout.status_code, 200, checkout.text)
            reference = checkout.json()["transaction_id"]
            with ThreadPoolExecutor(max_workers=2) as pool:
                def request_verification():
                    return self.client.post("/api/pagos/verify", headers=self.headers[1],
                                            json={"transaction_ref": reference})

                first = pool.submit(request_verification)
                try:
                    self.assertTrue(first_entered.wait(5))
                    with self.Session() as db:
                        available = db.scalar(select(PagoDeuna.referencia).where(
                            PagoDeuna.referencia == reference,
                        ).with_for_update(skip_locked=True))
                        self.assertEqual(available, reference, "La consulta al proveedor retiene la fila de pago")
                    second = pool.submit(request_verification)
                    self.assertTrue(both_entered.wait(5), "La segunda consulta no llegó al proveedor")
                finally:
                    release.set()
                    if not both_entered.is_set():
                        provider_calls.abort()
                responses = [first.result(10), second.result(10)]

        for response in responses:
            self.assertEqual(response.status_code, 200, response.text)
            self.assertTrue(response.json()["suscripcion_activada"])
        self.assertEqual(responses[0].json()["fecha_vencimiento"], responses[1].json()["fecha_vencimiento"])
        with self.Session() as db:
            history = db.get(PagoDeuna, reference).historial
            self.assertEqual(history.fecha_fin_cobertura, history.suscripcion.fecha_vencimiento)
            self.assertEqual(db.query(BusinessEmailOutbox).filter_by(usuario_id=self.uid[1], event="payment_confirmed").count(), 1)
            self.assertEqual(db.query(Notificacion).filter_by(usuario_id=self.uid[1], type="SUBSCRIPTION_PAYMENT_CONFIRMED").count(), 1)

    def test_deuna_payment_confirmation_queues_once_dispatches_email_and_resolves_notice(self):
        from tdservice.app.models.BusinessEmailOutbox import BusinessEmailOutbox
        from tdservice.app.models.Notificacion import Notificacion
        from tdservice.app.services.business_email_outbox import dispatch_business_emails
        from tdservice.app.core.email_config import email_config

        tx = self._checkout_and_verify_deuna(self.local_matriz)

        with self.Session() as db:
            outbox_rows = db.query(BusinessEmailOutbox).filter_by(usuario_id=self.uid[1], event="payment_confirmed").all()
            self.assertEqual(len(outbox_rows), 1)
            self.assertEqual(outbox_rows[0].status, "pending")
            self.assertIn(["Referencia", tx], outbox_rows[0].details)

            notifs = db.query(Notificacion).filter_by(usuario_id=self.uid[1], type="SUBSCRIPTION_PAYMENT_CONFIRMED").all()
            self.assertEqual(len(notifs), 1)
            self.assertEqual(notifs[0].target_route, "/subscription")
            self.assertIn("Matriz Norte", notifs[0].body)

        # Despachar outbox simulando SMTP2GO y verificar enlace firmado /#aviso/<jwt>.
        sent = []

        def fake_post(url, **kwargs):
            sent.append(kwargs["json"])
            return Mock(status_code=200, json=lambda: {"data": {"succeeded": 1, "email_id": "qa-smtp-subs-1"}})

        with patch.object(email_config, "smtp_email_api_key", "api-" + "a" * 32), \
             patch.object(email_config, "smtp_email_from", "no-responder@tiendabolsillo.com"), \
             patch.object(email_config, "smtp_email_from_name", "Tienda Bolsillo"), \
             patch.dict(os.environ, {"ENVIRONMENT": "local", "BUSINESS_PORTAL_URL": "http://localhost:3000"}), \
             patch("requests.post", side_effect=fake_post):
            dispatch_business_emails(limit=50)

        payment_emails = [m for m in sent if self.owner_email in m.get("to", [])]
        self.assertEqual(len(payment_emails), 1)
        self.assertIn(tx, payment_emails[0]["text_body"])
        m = re.search(r"/#aviso/([^\s]+)", payment_emails[0]["text_body"])
        self.assertIsNotNone(m, payment_emails[0]["text_body"])
        ref_token = m.group(1)

        # Resolver enlace firmado: solo el dueño autenticado puede resolverlo.
        self.assertIn(
            self.client.post("/api/email-notices/resolve", json={"reference": ref_token}).status_code,
            (401, 403),
        )
        self.assertEqual(
            self.client.post("/api/email-notices/resolve", headers=self.headers[2], json={"reference": ref_token}).status_code,
            403,
        )
        resolved = self.client.post("/api/email-notices/resolve", headers=self.headers[1], json={"reference": ref_token})
        self.assertEqual(resolved.status_code, 200, resolved.text)
        self.assertEqual(resolved.json(), {"section": "web/descargar-app", "solicitud_id": None, "event": "payment_confirmed"})

        # La campana /api/notifications devuelve la notificación in-app.
        notif_api = self.client.get("/api/notifications", headers=self.headers[1])
        self.assertEqual(notif_api.status_code, 200, notif_api.text)
        items = notif_api.json()["items"]
        self.assertTrue(any(item["type"] == "SUBSCRIPTION_PAYMENT_CONFIRMED" and item["target_route"] == "/subscription" for item in items))

    def test_chas_approved_and_rejected_payments_emit_notifications(self):
        from tdservice.app.models.BusinessEmailOutbox import BusinessEmailOutbox
        from tdservice.app.models.Notificacion import Notificacion
        from tdservice.app.services.chas_service import ChasQr

        calls = {"status": "APPROVED"}

        class FakeChas:
            async def create(self, client, reference, amount):
                return ChasQr(f"chas-{reference}", "iVBORw0KGgo=", datetime.now(UTC) + timedelta(minutes=15))

            async def status(self, client, order_id, reference, amount):
                return calls["status"]

        with patch("tdservice.app.api.v1.chas.chas_client", FakeChas), \
             patch("tdservice.app.services.chas_checkout.chas_client", FakeChas), \
             patch("tdservice.app.api.v1.chas.new_checkouts_enabled", return_value=True):
            # 1) Pago CHAS aprobado en sucursal -> activa + encola payment_confirmed + notificación in-app.
            c1 = self.client.post(
                "/api/pagos/chas/checkout",
                headers=self.headers[1],
                json={"plan_id": self.plan_mensual_id, "local_id": self.local_sucursal, "request_id": str(uuid4())},
            )
            self.assertEqual(c1.status_code, 200, c1.text)
            tx1 = c1.json()["transaction_id"]
            v1 = self.client.post("/api/pagos/chas/verify", headers=self.headers[1], json={"transaction_ref": tx1})
            self.assertEqual(v1.status_code, 200, v1.text)
            self.assertEqual(v1.json()["status"], "APPROVED")

            # 2) Pago CHAS rechazado en matriz -> notificación SUBSCRIPTION_PAYMENT_REJECTED y NINGÚN correo payment_confirmed nuevo.
            calls["status"] = "REJECTED"
            c2 = self.client.post(
                "/api/pagos/chas/checkout",
                headers=self.headers[1],
                json={"plan_id": self.plan_mensual_id, "local_id": self.local_matriz, "request_id": str(uuid4())},
            )
            self.assertEqual(c2.status_code, 200, c2.text)
            tx2 = c2.json()["transaction_id"]
            v2 = self.client.post("/api/pagos/chas/verify", headers=self.headers[1], json={"transaction_ref": tx2})
            self.assertEqual(v2.status_code, 200, v2.text)
            self.assertEqual(v2.json()["status"], "REJECTED")

        with self.Session() as db:
            confirmed = db.query(BusinessEmailOutbox).filter_by(usuario_id=self.uid[1], event="payment_confirmed").all()
            self.assertEqual(len(confirmed), 1)
            self.assertIn(f"CHAS-{tx1}", str(confirmed[0].details))

            rejected = db.query(Notificacion).filter_by(usuario_id=self.uid[1], type="SUBSCRIPTION_PAYMENT_REJECTED").all()
            self.assertEqual(len(rejected), 1)
            self.assertEqual(rejected[0].target_route, "/subscription")

    def test_crm_approve_and_reject_payment_notify_owner_idempotently(self):
        from tdservice.app.models.BusinessEmailOutbox import BusinessEmailOutbox
        from tdservice.app.models.Notificacion import Notificacion
        from tdservice.app.models.Suscripcion import HistorialPago, SuscripcionNegocio
        from tdservice.app.utils.launch_bonus import record_local_activation

        with self.Session() as db:
            record_local_activation(db, self.local_matriz, self.pid)
            record_local_activation(db, self.local_sucursal, self.pid)
            db.flush()
            sub1 = db.query(SuscripcionNegocio).filter_by(local_id=self.local_matriz).one()
            sub2 = db.query(SuscripcionNegocio).filter_by(local_id=self.local_sucursal).one()
            p_ok = HistorialPago(
                suscripcion_id=sub1.id,
                plan_id=self.plan_mensual_id,
                duracion_dias=30,
                transaccion_id_deuna=f"CRM-OK-{uuid4().hex[:6]}",
                monto=5.74,
                estado_pago="PENDING",
            )
            p_bad = HistorialPago(
                suscripcion_id=sub2.id,
                plan_id=self.plan_mensual_id,
                duracion_dias=30,
                transaccion_id_deuna=f"CRM-NO-{uuid4().hex[:6]}",
                monto=5.74,
                estado_pago="PENDING",
            )
            db.add_all([p_ok, p_bad])
            db.commit()
            id_ok, id_bad = p_ok.id, p_bad.id

        # Aprobar pago desde Contabilidad y reintentar -> solo 1 correo y 1 notificación.
        ref_confirm = f"BCO-PICHINCHA-{uuid4().hex[:8].upper()}"
        r1 = self.client.post(
            f"/api/admin/crm/pagos/{id_ok}/aprobar",
            headers=self.headers[0],
            json={"transaccion_confirmada": ref_confirm},
        )
        self.assertEqual(r1.status_code, 200, r1.text)
        r1_dup = self.client.post(
            f"/api/admin/crm/pagos/{id_ok}/aprobar",
            headers=self.headers[0],
            json={"transaccion_confirmada": ref_confirm},
        )
        self.assertEqual(r1_dup.status_code, 200, r1_dup.text)

        # Rechazar segundo pago desde Contabilidad.
        r2 = self.client.post(
            f"/api/admin/crm/pagos/{id_bad}/rechazar",
            headers=self.headers[0],
            json={"motivo": "Comprobante repetido sin respaldo"},
        )
        self.assertEqual(r2.status_code, 200, r2.text)

        with self.Session() as db:
            emails = db.query(BusinessEmailOutbox).filter_by(usuario_id=self.uid[1], event="payment_confirmed").all()
            self.assertEqual(len(emails), 1)
            self.assertIn(["Referencia", ref_confirm], emails[0].details)
            notifs = db.query(Notificacion).filter_by(usuario_id=self.uid[1]).order_by(Notificacion.id).all()
            self.assertEqual([n.type for n in notifs], ["SUBSCRIPTION_PAYMENT_CONFIRMED", "SUBSCRIPTION_PAYMENT_REJECTED"])
            self.assertIn("Comprobante repetido sin respaldo", notifs[1].body)

    def test_reminders_create_outbox_emails_and_resolve_to_suscripciones_per_local(self):
        from tdservice.app.models.BusinessEmailOutbox import BusinessEmailOutbox
        from tdservice.app.models.Notificacion import Notificacion
        from tdservice.app.models import Proveedor
        from tdservice.app.models.Suscripcion import SuscripcionNegocio
        from tdservice.app.models.enums import EstadoProveedorEnum
        from tdservice.app.services.email_notice_links import notice_reference
        from tdservice.app.services.subscription_email_reminders import create_subscription_email_reminders
        from tdservice.app.utils.launch_bonus import record_local_activation
        from tdservice.app.utils.subscription_alerts import create_subscription_reminders

        now = datetime.now()
        with self.Session() as db:
            db.get(Proveedor, self.pid).estado = EstadoProveedorEnum.ACTIVO
            record_local_activation(db, self.local_matriz, self.pid, now=now)
            record_local_activation(db, self.local_sucursal, self.pid, now=now)
            db.flush()
            for local_id, days in ((self.local_matriz, 10), (self.local_sucursal, 7)):
                sub = db.query(SuscripcionNegocio).filter_by(local_id=local_id).one()
                sub.fecha_vencimiento = now + timedelta(days=days)
            db.commit()

        with self.Session() as db:
            self.assertEqual(create_subscription_reminders(db, now=now), 2)
            self.assertEqual(create_subscription_email_reminders(db, now=now), 2)
            db.commit()
            self.assertEqual(create_subscription_reminders(db, now=now), 0)
            self.assertEqual(create_subscription_email_reminders(db, now=now), 0)

            emails = db.query(BusinessEmailOutbox).filter_by(usuario_id=self.uid[1]).order_by(BusinessEmailOutbox.id).all()
            self.assertEqual({(e.event, e.local_id) for e in emails}, {
                ("trial_10_days", self.local_matriz), ("trial_7_days", self.local_sucursal),
            })
            self.assertEqual(len(emails), 2)
            notifs = db.query(Notificacion).filter_by(usuario_id=self.uid[1], type="SUBSCRIPTION_EXPIRATION_REMINDER").all()
            self.assertEqual(len(notifs), 2)
            trial_10_row = next(e for e in emails if e.event == "trial_10_days")
            token = notice_reference(trial_10_row)

        res = self.client.post("/api/email-notices/resolve", headers=self.headers[1], json={"reference": token})
        self.assertEqual(res.status_code, 200, res.text)
        self.assertEqual(res.json(), {
            "section": "suscripciones", "solicitud_id": None, "event": "trial_10_days", "local_id": self.local_matriz,
        })

    def test_verify_rollback_leaves_no_orphan_email_or_notification(self):
        from tdservice.app.models.BusinessEmailOutbox import BusinessEmailOutbox
        from tdservice.app.models.Notificacion import Notificacion
        from tdservice.app.models.Suscripcion import HistorialPago
        from tdservice.app.services.deuna_service import DeunaService

        class FakeDeuna(DeunaService):
            def __init__(self):
                pass

            async def request_payment(self, **kwargs):
                return {"deeplink": "https://pagos.deunaapp.com/pay/rollback"}

            async def verify_payment(self, **kwargs):
                return {"status": "APPROVED"}

        with patch("tdservice.app.api.v1.pagos.DeunaService", FakeDeuna):
            c = self.client.post(
                "/api/pagos/checkout",
                headers=self.headers[1],
                json={"plan_id": self.plan_mensual_id, "local_id": self.local_matriz},
            )
            tx = c.json()["transaction_id"]
            with patch(
                "tdservice.app.services.subscription_notifications.enqueue_business_email",
                side_effect=RuntimeError("simulated outbox failure"),
            ):
                r = self.client.post("/api/pagos/verify", headers=self.headers[1], json={"transaction_ref": tx})
                self.assertEqual(r.status_code, 500)

        with self.Session() as db:
            hp = db.query(HistorialPago).filter_by(transaccion_id_deuna=tx).one()
            self.assertEqual(hp.estado_pago, "PENDING")
            self.assertEqual(db.query(BusinessEmailOutbox).filter_by(usuario_id=self.uid[1]).count(), 0)
            self.assertEqual(db.query(Notificacion).filter_by(usuario_id=self.uid[1]).count(), 0)


if __name__ == "__main__":
    unittest.main(verbosity=2)
