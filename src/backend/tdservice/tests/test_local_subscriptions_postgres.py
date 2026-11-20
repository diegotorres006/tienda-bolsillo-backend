"""Integración aislada: TEST_POSTGRES_URL debe apuntar a PostgreSQL de localhost.

Crea y elimina únicamente un esquema aleatorio tb_bonus_* de esta ejecución.
La pasarela se sustituye por una simulación; no se envían pagos ni mensajes.
"""
import asyncio
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta
import importlib.util
import os
from pathlib import Path
import sys
import types
import unittest
from unittest.mock import patch
from uuid import uuid4

from sqlalchemy import create_engine, text
from sqlalchemy.engine import make_url
from sqlalchemy.orm import DeclarativeBase, Session, configure_mappers, sessionmaker

ROOT=Path(__file__).parents[1]
BACKEND=ROOT.parents[2]
URL=os.getenv('TEST_POSTGRES_URL')


@unittest.skipUnless(URL, 'Configurar TEST_POSTGRES_URL para la integración PostgreSQL local')
class LocalPostgresTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if make_url(URL).host not in ('127.0.0.1','localhost'):
            raise RuntimeError('Esta prueba solo permite localhost; nunca usar producción')
        cls.schema='tb_bonus_'+uuid4().hex
        cls.admin=create_engine(URL,isolation_level='AUTOCOMMIT')
        with cls.admin.connect() as db:db.execute(text('CREATE SCHEMA '+cls.schema))
        cls.engine=create_engine(URL,connect_args={'options':f'-c search_path={cls.schema} -c timezone=America/Guayaquil'})
        now=datetime.now()
        with cls.engine.begin() as db:
            db.execute(text("""
                CREATE TYPE estado_suscripcion_enum AS ENUM('ACTIVA','VENCIDA','CANCELADA','PERIODO_GRACIA','PENDIENTE_PAGO');
                CREATE TYPE tipo_plan_enum AS ENUM('FREEMIUM','PREMIUM_MENSUAL','PREMIUM_SEMESTRAL','PREMIUM_ANUAL');
                CREATE TYPE tipo_local_enum AS ENUM('MATRIZ','SUCURSAL');
                CREATE TYPE estado_local_enum AS ENUM('ACTIVO','INACTIVO');
                CREATE TABLE usuarios(id INTEGER PRIMARY KEY,estado TEXT);
                CREATE TABLE proveedores(id INTEGER PRIMARY KEY,usuario_id INTEGER,estado TEXT);
                CREATE TABLE locales_proveedor(id INTEGER PRIMARY KEY,proveedor_id INTEGER REFERENCES proveedores(id),
                    matriz_id INTEGER,tipo_local tipo_local_enum,codigo_local VARCHAR(20),nombre_local VARCHAR(100),
                    activo_recibir_solicitudes BOOLEAN DEFAULT TRUE,estado estado_local_enum,
                    created_at TIMESTAMP DEFAULT now(),updated_at TIMESTAMP DEFAULT now());
                CREATE TABLE planes(id SERIAL PRIMARY KEY,tipo tipo_plan_enum UNIQUE NOT NULL,nombre VARCHAR(100),descripcion VARCHAR(255),
                    precio NUMERIC(10,2) NOT NULL,duracion_dias INTEGER,dias_prueba_gratis INTEGER DEFAULT 0,
                    is_active BOOLEAN DEFAULT TRUE,created_at TIMESTAMP DEFAULT now(),updated_at TIMESTAMP DEFAULT now());
                CREATE TABLE suscripciones(id SERIAL PRIMARY KEY,proveedor_id INTEGER REFERENCES proveedores(id),plan_id INTEGER REFERENCES planes(id),
                    estado estado_suscripcion_enum DEFAULT 'PERIODO_GRACIA',fecha_inicio TIMESTAMP DEFAULT now(),fecha_vencimiento TIMESTAMP,
                    renovacion_automatica BOOLEAN DEFAULT FALSE,created_at TIMESTAMP DEFAULT now(),updated_at TIMESTAMP DEFAULT now());
                CREATE TABLE historial_pagos(id SERIAL PRIMARY KEY,suscripcion_id INTEGER REFERENCES suscripciones(id),
                    transaccion_id_deuna VARCHAR(100) UNIQUE,monto NUMERIC(10,2),moneda VARCHAR(3) DEFAULT 'USD',
                    estado_pago VARCHAR(50) DEFAULT 'PENDING',deeplink VARCHAR(255),created_at TIMESTAMP DEFAULT now(),updated_at TIMESTAMP DEFAULT now());
                CREATE TABLE notificaciones(id SERIAL PRIMARY KEY,usuario_id INTEGER,title VARCHAR(255),body TEXT,type VARCHAR(50),
                    is_read BOOLEAN,es_finalizada BOOLEAN,created_at TIMESTAMP);
                INSERT INTO usuarios VALUES(1,'ACTIVO'),(2,'ACTIVO'),(3,'ACTIVO'),(4,'ACTIVO');
                INSERT INTO proveedores VALUES(1,1,'ACTIVO'),(2,2,'ACTIVO'),(3,3,'ACTIVO'),(4,4,'ACTIVO');
                INSERT INTO locales_proveedor(id,proveedor_id,tipo_local,estado,nombre_local) VALUES
                    (10,1,'MATRIZ','ACTIVO','Matriz 1'),(11,1,'SUCURSAL','ACTIVO','Sucursal 1'),
                    (20,2,'MATRIZ','ACTIVO','Matriz 2'),(21,2,'SUCURSAL','ACTIVO','Sucursal 2'),
                    (30,3,'MATRIZ','ACTIVO','Matriz 3'),(40,4,'MATRIZ','ACTIVO','Matriz 4'),(41,4,'SUCURSAL','ACTIVO','Sucursal 4');
                INSERT INTO planes(tipo,nombre,precio,duracion_dias,dias_prueba_gratis) VALUES
                    ('FREEMIUM','Freemium',0,NULL,90),('PREMIUM_MENSUAL','Mensual',4.99,30,0),('PREMIUM_ANUAL','Anual',39.99,365,0);
            """))
            for provider,plan,start,end in ((1,1,now-timedelta(days=10),now+timedelta(days=80)),(2,2,now-timedelta(days=10),now+timedelta(days=20)),(3,1,now-timedelta(days=90),now-timedelta(days=5))):
                db.execute(text("INSERT INTO suscripciones(proveedor_id,plan_id,estado,fecha_inicio,fecha_vencimiento) VALUES(:p,:plan,'ACTIVA',:start,:end)"),dict(p=provider,plan=plan,start=start,end=end))
            db.execute(text("INSERT INTO historial_pagos(suscripcion_id,transaccion_id_deuna,monto,estado_pago) VALUES(2,'historico-aprobado',5.74,'APPROVED')"))
        cls.old_free_end=now+timedelta(days=80)
        migrations=BACKEND/'database/migrations'
        for name in ('114_bono_lanzamiento_45_dias.sql','115_suscripciones_por_local.sql','115_suscripciones_por_local.sql'):
            with cls.engine.connect().execution_options(isolation_level='AUTOCOMMIT') as db:
                db.exec_driver_sql((migrations/name).read_text(encoding='utf-8'))
        for name in ('120_chas_subscription_payments.sql','123_card_subscription_payments.sql','124_deuna_subscription_payments.sql'):
            with cls.engine.connect() as db:
                db.exec_driver_sql((migrations/name).read_text(encoding='utf-8'))
                db.commit()
        # Importar modelos reales sin ejecutar el __init__ que arranca la API.
        package_spec=importlib.util.spec_from_file_location('tdservice',ROOT/'src/tdservice/__init__.py')
        sys.modules['tdservice']=importlib.util.module_from_spec(package_spec)
        fake=types.ModuleType('tdservice.app.core.database')
        fake.Base=type('TestBase',(DeclarativeBase,),{})
        fake.get_db=lambda:None
        fake.SessionLocal=sessionmaker(cls.engine)
        sys.modules[fake.__name__]=fake
        os.environ.setdefault('JWT_SECRET_KEY','local-test-key-not-for-production-000000')
        import tdservice.app.models
        configure_mappers()
        from tdservice.app.api.v1 import pagos
        from tdservice.app.utils import launch_bonus
        cls.pagos=pagos;cls.bonus=launch_bonus

    @classmethod
    def tearDownClass(cls):
        cls.engine.dispose()
        with cls.admin.connect() as db:db.execute(text('DROP SCHEMA '+cls.schema+' CASCADE'))
        cls.admin.dispose()

    def test_01_migration_keeps_history_without_cloning_paid_branches(self):
        with self.engine.connect() as db:
            self.assertEqual(db.execute(text("SELECT dias_prueba_gratis FROM planes WHERE tipo='FREEMIUM'")).scalar_one(),45)
            self.assertEqual(db.execute(text('SELECT fecha_vencimiento FROM suscripciones WHERE local_id=10')).scalar_one(),self.old_free_end)
            self.assertEqual(db.execute(text('SELECT fecha_vencimiento FROM suscripciones WHERE local_id=11')).scalar_one(),self.old_free_end)
            self.assertEqual(db.execute(text("SELECT estado::text FROM suscripciones WHERE local_id=21")).scalar_one(),'VENCIDA')
            self.assertEqual(db.execute(text("SELECT s.local_id FROM historial_pagos h JOIN suscripciones s ON s.id=h.suscripcion_id WHERE h.transaccion_id_deuna='historico-aprobado'")).scalar_one(),20)
            self.assertEqual(db.execute(text('SELECT COUNT(*) FROM suscripciones WHERE proveedor_id=1')).scalar_one(),2)

    def test_02_real_checkout_verify_and_retry_with_fake_gateway(self):
        class Gateway(self.pagos.DeunaService):
            def __init__(self): pass
            async def request_payment(self,**kwargs):return {'deeplink':'https://pagos.deunaapp.com/test-payment'}
            async def verify_payment(self,**kwargs):return {
                'status':'APPROVED','internalTransactionReference':kwargs['transaction_ref'],
                'amount':'5.74','currency':'USD',
            }
        user=types.SimpleNamespace(proveedor_operado=types.SimpleNamespace(id=4),local_operado_id=None)
        from tdservice.app.schemas.pagos import CheckoutRequest,VerifyPaymentRequest
        with patch.object(self.pagos,'DeunaService',Gateway):
            with Session(self.engine) as db:
                request_id=uuid4()
                checkout=asyncio.run(self.pagos.checkout(CheckoutRequest(plan_id=2,local_id=40,request_id=request_id),user,db))
                self.assertEqual(checkout.local_id,40)
                self.assertEqual(asyncio.run(self.pagos.checkout(
                    CheckoutRequest(plan_id=2,local_id=40,request_id=request_id),user,db
                )).transaction_id,checkout.transaction_id)
                # Abrir checkout no cambia a Premium antes de que se confirme el pago.
                self.assertEqual(db.execute(text('SELECT plan_id FROM suscripciones WHERE local_id=40')).scalar_one(),1)
                result=asyncio.run(self.pagos.verify_payment(VerifyPaymentRequest(transaction_ref=checkout.transaction_id),user,db))
                self.assertEqual(result.bono_dias,45)
                retry=asyncio.run(self.pagos.verify_payment(VerifyPaymentRequest(transaction_ref=checkout.transaction_id),user,db))
                self.assertEqual(retry.fecha_vencimiento,result.fecha_vencimiento)
                self.assertEqual(result.fecha_vencimiento-result.fecha_inicio_periodo_pagado,timedelta(days=30))
                status=asyncio.run(self.pagos.mi_suscripcion(local_id=40,current_user=user,db=db))
                self.assertEqual(status.local_id,40)
                self.assertFalse(status.requiere_suscripcion)
                statuses=asyncio.run(self.pagos.mis_suscripciones(user,db))
                self.assertEqual([item.local_id for item in statuses],[40])
                self.assertEqual(db.execute(text('SELECT monto FROM historial_pagos WHERE transaccion_id_deuna=:ref'),{'ref':checkout.transaction_id}).scalar_one(),__import__('decimal').Decimal('5.74'))
            with Session(self.engine) as db,db.begin():self.bonus.record_local_activation(db,41,4)
            with Session(self.engine) as db:
                self.assertEqual(db.execute(text('SELECT plan_id FROM suscripciones WHERE local_id=41')).scalar_one(),1)

    def test_03_two_simultaneous_payments_do_not_repeat_bonus_or_lose_days(self):
        now=datetime.now()
        with self.engine.begin() as db:
            db.execute(text("INSERT INTO locales_proveedor(id,proveedor_id,tipo_local,estado) VALUES(42,4,'SUCURSAL','ACTIVO')"))
        with Session(self.engine) as db,db.begin():self.bonus.record_local_activation(db,42,4,now)
        with self.engine.begin() as db:
            ids=[db.execute(text("INSERT INTO historial_pagos(suscripcion_id,plan_id,duracion_dias,monto) SELECT id,2,30,5.74 FROM suscripciones WHERE local_id=42 RETURNING id")).scalar_one() for _ in range(2)]
        def confirm(payment):
            with Session(self.engine) as db,db.begin():return self.bonus.confirm_local_payment(db,payment,4,now)
        with ThreadPoolExecutor(max_workers=2) as pool:results=list(pool.map(confirm,ids))
        self.assertEqual(sorted(r['bono_dias'] for r in results),[0,45])
        with self.engine.connect() as db:
            self.assertEqual(db.execute(text('SELECT fecha_vencimiento FROM suscripciones WHERE local_id=42')).scalar_one(),now+timedelta(days=150))

    def test_04_reminders_are_separate_per_local_and_not_duplicated(self):
        from tdservice.app.utils.subscription_alerts import create_subscription_reminders
        now=datetime.now()
        with Session(self.engine) as db,db.begin():
            db.execute(text("INSERT INTO locales_proveedor(id,proveedor_id,tipo_local,estado) "
                            "VALUES (46,4,'SUCURSAL','ACTIVO'), (47,4,'SUCURSAL','ACTIVO')"))
            for local_id in (46, 47):
                self.bonus.record_local_activation(db, local_id, 4, now)
            db.execute(text("UPDATE suscripciones SET fecha_vencimiento=:end WHERE local_id IN (46,47)"),{'end':now+timedelta(days=10)})
            before = db.execute(text('SELECT COUNT(*) FROM notificaciones WHERE usuario_id=4')).scalar_one()
            self.assertGreaterEqual(create_subscription_reminders(db,now),2)
            self.assertEqual(create_subscription_reminders(db,now),0)
            self.assertEqual(db.execute(text('SELECT COUNT(*) FROM notificaciones WHERE usuario_id=4')).scalar_one(),before+2)

    def test_05_rejected_payment_keeps_trial_and_other_local_is_forbidden(self):
        class Gateway(self.pagos.DeunaService):
            def __init__(self): pass
            async def request_payment(self,**kwargs):return {'deeplink':'https://pagos.deunaapp.com/test-payment'}
            async def verify_payment(self,**kwargs):return {'status':'REJECTED'}
        from fastapi import HTTPException
        from tdservice.app.schemas.pagos import CheckoutRequest,VerifyPaymentRequest
        user=types.SimpleNamespace(proveedor_operado=types.SimpleNamespace(id=4),local_operado_id=None)
        with self.engine.begin() as db:
            db.execute(text("INSERT INTO locales_proveedor(id,proveedor_id,tipo_local,estado) VALUES(43,4,'SUCURSAL','ACTIVO')"))
        with patch.object(self.pagos,'DeunaService',Gateway),Session(self.engine) as db:
            with self.assertRaises(HTTPException) as error:
                asyncio.run(self.pagos.checkout(CheckoutRequest(plan_id=2,local_id=10),user,db))
            self.assertEqual(error.exception.status_code,403)
            payment=asyncio.run(self.pagos.checkout(CheckoutRequest(plan_id=2,local_id=43),user,db))
            before=db.execute(text('SELECT plan_id,fecha_vencimiento FROM suscripciones WHERE local_id=43')).one()
            result=asyncio.run(self.pagos.verify_payment(VerifyPaymentRequest(transaction_ref=payment.transaction_id),user,db))
            self.assertFalse(result.suscripcion_activada)
            self.assertEqual(db.execute(text('SELECT plan_id,fecha_vencimiento FROM suscripciones WHERE local_id=43')).one(),before)

    def test_06_chas_reuses_pending_checkout_and_activates_local_once(self):
        from datetime import UTC
        from decimal import Decimal
        from fastapi import HTTPException
        from tdservice.app.api.v1 import chas
        from tdservice.app.services import chas_checkout
        from tdservice.app.services.chas_service import ChasQr

        self.apply_chas_migration()
        with self.engine.begin() as db:
            db.execute(text("INSERT INTO locales_proveedor(id,proveedor_id,tipo_local,estado) "
                            "VALUES(44,4,'SUCURSAL','ACTIVO')"))
        user = types.SimpleNamespace(proveedor_operado=types.SimpleNamespace(id=4), local_operado_id=44)
        other = types.SimpleNamespace(proveedor_operado=types.SimpleNamespace(id=4), local_operado_id=41)
        request = chas.CheckoutRequest(plan_id=2, local_id=44, request_id=uuid4())
        calls = {"create": 0, "status": 0}

        class Gateway:
            async def create(self, client, reference, amount):
                calls["create"] += 1
                self_assert.assertEqual(amount, Decimal("5.74"))
                return ChasQr("sandbox-44", "iVBORw0KGgo=", datetime.now(UTC) + timedelta(minutes=15))
            async def status(self, client, order_id, reference, amount):
                calls["status"] += 1
                self_assert.assertEqual(order_id, "sandbox-44")
                await asyncio.sleep(0.1)
                return "APPROVED"

        self_assert = self
        with patch.object(chas, "chas_client", Gateway), patch.object(chas_checkout, "chas_client", Gateway), \
                patch.object(chas, "new_checkouts_enabled", return_value=True), Session(self.engine) as db:
            checkout = asyncio.run(chas.checkout(request, user, db))
            self.assertEqual((checkout.status, checkout.local_id, checkout.suscripcion_activada), ("PENDING", 44, False))
            self.assertEqual(asyncio.run(chas.checkout(request, user, db)), checkout)
            recovery = chas.CheckoutRequest(plan_id=2, local_id=44, request_id=uuid4())
            self.assertEqual(asyncio.run(chas.checkout(recovery, user, db)), checkout)
            verify = chas.VerifyRequest(transaction_ref=checkout.transaction_id)
            with self.assertRaises(HTTPException) as error:
                asyncio.run(chas.verify(verify, other, db))
            self.assertEqual(error.exception.status_code, 404)
            db.rollback()

            def confirm(_):
                with Session(self.engine) as concurrent_db:
                    return asyncio.run(chas.verify(verify, user, concurrent_db))

            with ThreadPoolExecutor(max_workers=2) as pool:
                list(pool.map(confirm, range(2)))
            self.assertTrue(asyncio.run(chas.verify(verify, user, db)).suscripcion_activada)
            history = db.execute(text("SELECT h.bono_dias,h.fecha_inicio_periodo_pagado,h.fecha_fin_cobertura "
                                      "FROM historial_pagos h JOIN pagos_chas c ON c.historial_id=h.id "
                                      "WHERE c.referencia=:id"), {"id": checkout.transaction_id}).one()
            self.assertEqual(history.bono_dias, 45)
            self.assertEqual(history.fecha_fin_cobertura - history.fecha_inicio_periodo_pagado, timedelta(days=30))
            self.assertEqual(calls, {"create": 1, "status": 1})
            self.assertEqual(asyncio.run(chas.checkout(request, user, db)).status, "APPROVED")
            recovered = asyncio.run(chas.checkout(recovery, user, db))
            self.assertEqual((recovered.transaction_id, recovered.status), (checkout.transaction_id, "APPROVED"))
            self.assertEqual(calls, {"create": 1, "status": 1})

    def test_07_chas_unknown_attempt_blocks_regeneration_and_webhook_requires_key(self):
        from fastapi import HTTPException
        from tdservice.app.api.v1 import chas
        from tdservice.app.services.chas_service import ChasError

        self.apply_chas_migration()
        with self.engine.begin() as db:
            db.execute(text("INSERT INTO locales_proveedor(id,proveedor_id,tipo_local,estado) "
                            "VALUES(45,4,'SUCURSAL','ACTIVO')"))
        user = types.SimpleNamespace(proveedor_operado=types.SimpleNamespace(id=4), local_operado_id=45)
        calls = []
        class Gateway:
            async def create(self, client, reference, amount):
                calls.append(reference)
                raise ChasError("simulated timeout")
        with patch.object(chas, "chas_client", Gateway), patch.object(chas, "new_checkouts_enabled", return_value=True), \
                patch.dict(os.environ, {"CHAS_WEBHOOK_KEY": "test-webhook-key"}), Session(self.engine) as db:
            def checkout():
                return asyncio.run(chas.checkout(chas.CheckoutRequest(plan_id=2, local_id=45, request_id=uuid4()), user, db))
            first = checkout()
            self.assertEqual(first.status, "UNKNOWN")
            self.assertEqual(checkout().transaction_id, first.transaction_id)
            self.assertEqual(calls, [first.transaction_id])
            with self.assertRaises(HTTPException) as error:
                chas.webhook(chas.NotificationRequest(orderId="unrecognised"), "bad", db)
            self.assertEqual(error.exception.status_code, 401)
            self.assertEqual(chas.webhook(chas.NotificationRequest(orderId="unrecognised"), "test-webhook-key", db).status_code, 202)

    def apply_chas_migration(self):
        with self.engine.connect() as db:
            db.exec_driver_sql((BACKEND / "database/migrations/120_chas_subscription_payments.sql").read_text())
            db.commit()
