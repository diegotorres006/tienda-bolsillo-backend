from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta
import importlib.util
from pathlib import Path
import tempfile
import unittest

from sqlalchemy import create_engine, text
from sqlalchemy.orm import Session

spec=importlib.util.spec_from_file_location("launch_bonus",Path(__file__).parents[1]/"src/tdservice/app/utils/launch_bonus.py")
bonus=importlib.util.module_from_spec(spec)
spec.loader.exec_module(bonus)
NOW=datetime(2026,11,6,12)


class LaunchBonusTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory()
        self.engine=create_engine("sqlite:///"+str(Path(self.tmp.name)/"bonus.db"))
        with self.engine.begin() as db:
            for sql in (
                "CREATE TABLE planes(id INTEGER PRIMARY KEY,tipo TEXT)",
                "CREATE TABLE locales_proveedor(id INTEGER PRIMARY KEY,proveedor_id INTEGER,tipo_local TEXT,estado TEXT)",
                "CREATE TABLE suscripciones(id INTEGER PRIMARY KEY,local_id INTEGER UNIQUE NOT NULL,proveedor_id INTEGER,plan_id INTEGER,estado TEXT,fecha_inicio TIMESTAMP,fecha_vencimiento TIMESTAMP,updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP)",
                "CREATE TABLE bonos_lanzamiento_local(local_id INTEGER PRIMARY KEY,proveedor_id INTEGER,fecha_inicio TIMESTAMP,fecha_vencimiento TIMESTAMP,premium_bono_aplicado_at TIMESTAMP)",
                "CREATE TABLE historial_pagos(id INTEGER PRIMARY KEY,suscripcion_id INTEGER,plan_id INTEGER,duracion_dias INTEGER,estado_pago TEXT DEFAULT 'PENDING',bono_dias INTEGER DEFAULT 0,fecha_inicio_periodo_pagado TIMESTAMP,fecha_fin_cobertura TIMESTAMP,updated_at TIMESTAMP)",
                "INSERT INTO planes VALUES(1,'FREEMIUM'),(2,'PREMIUM_MENSUAL'),(3,'PREMIUM_ANUAL')",
                "INSERT INTO locales_proveedor VALUES(10,1,'MATRIZ','ACTIVO'),(11,1,'SUCURSAL','ACTIVO'),(20,2,'MATRIZ','ACTIVO')",
            ): db.execute(text(sql))

    def tearDown(self):
        self.engine.dispose(); self.tmp.cleanup()

    def activate(self,local=10,provider=1,now=NOW):
        with Session(self.engine) as db,db.begin():
            return bonus.record_local_activation(db,local,provider,now)

    def payment(self,local=10,plan=2,duration=30):
        with self.engine.begin() as db:
            return db.execute(text("INSERT INTO historial_pagos(suscripcion_id,plan_id,duracion_dias) SELECT id,:plan,:duration FROM suscripciones WHERE local_id=:local RETURNING id"),{'plan':plan,'duration':duration,'local':local}).scalar_one()

    def confirm(self,payment,provider=1,now=NOW):
        with Session(self.engine) as db,db.begin():
            return bonus.confirm_local_payment(db,payment,provider,now)

    def test_exactly_45_days(self):
        for start in (NOW,datetime(2026,12,15),datetime(2028,2,1)):
            self.assertEqual(bonus.launch_bonus_expiration(start)-start,timedelta(days=45))

    def test_retry_and_owner_validation(self):
        self.assertFalse(self.activate(provider=2));self.assertFalse(self.activate(local=999))
        self.assertTrue(self.activate());self.assertFalse(self.activate(now=NOW+timedelta(days=20)))
        with self.engine.connect() as db:
            self.assertEqual(db.execute(text("SELECT COUNT(*) FROM suscripciones")).scalar_one(),1)
            self.assertEqual(db.execute(text("SELECT fecha_vencimiento FROM suscripciones")).scalar_one(),'2026-12-21 12:00:00')

    def test_branch_has_its_own_clock_and_subscription(self):
        self.activate();self.activate(local=11,now=NOW+timedelta(days=20))
        with self.engine.connect() as db:
            ends=db.execute(text("SELECT local_id,fecha_vencimiento FROM suscripciones ORDER BY local_id")).all()
            self.assertEqual(ends,[(10,'2026-12-21 12:00:00'),(11,'2027-01-10 12:00:00')])

    def test_first_premium_during_trial_preserves_remaining_and_adds_45(self):
        self.activate();self.activate(local=11)
        result=self.confirm(self.payment(),now=NOW+timedelta(days=5))
        self.assertEqual(result['bono_dias'],45)
        self.assertEqual(result['fecha_inicio_periodo_pagado'],NOW+timedelta(days=90))
        self.assertEqual(result['fecha_vencimiento'],NOW+timedelta(days=120))
        with self.engine.connect() as db:
            self.assertEqual(db.execute(text("SELECT plan_id FROM suscripciones WHERE local_id=11")).scalar_one(),1)
            self.assertEqual(db.execute(text("SELECT fecha_vencimiento FROM suscripciones WHERE local_id=11")).scalar_one(),'2026-12-21 12:00:00')

    def test_expired_trial_does_not_get_extra_bonus(self):
        self.activate()
        result=self.confirm(self.payment(),now=NOW+timedelta(days=45))
        self.assertEqual(result['bono_dias'],0)
        self.assertEqual(result['fecha_vencimiento'],NOW+timedelta(days=75))

    def test_payment_after_trial_starts_paid_period_now(self):
        self.activate()
        result=self.confirm(self.payment(),now=NOW+timedelta(days=46))
        self.assertEqual(result['bono_dias'],0)
        self.assertEqual(result['fecha_inicio_periodo_pagado'],NOW+timedelta(days=46))
        self.assertEqual(result['fecha_vencimiento'],NOW+timedelta(days=76))

    def test_renewal_and_plan_change_do_not_repeat_bonus(self):
        self.activate()
        first=self.payment();self.confirm(first)
        result=self.confirm(self.payment(plan=3,duration=365),now=NOW+timedelta(days=1))
        self.assertEqual(result['bono_dias'],0)
        self.assertEqual(result['fecha_vencimiento'],NOW+timedelta(days=485))
        replay=self.confirm(first)
        self.assertEqual(replay['fecha_vencimiento'],NOW+timedelta(days=120))

    def test_payments_keep_the_plan_that_was_purchased(self):
        self.activate();monthly=self.payment();annual=self.payment(plan=3,duration=365)
        self.confirm(monthly)
        self.confirm(annual)
        with self.engine.connect() as db:
            self.assertEqual(db.execute(text("SELECT plan_id FROM suscripciones")).scalar_one(),3)
            self.assertEqual(db.execute(text("SELECT SUM(bono_dias) FROM historial_pagos")).scalar_one(),45)

    def test_other_provider_cannot_confirm_payment(self):
        self.activate()
        with self.assertRaises(PermissionError):self.confirm(self.payment(),provider=2)

    def test_rollback_does_not_consume_trial_or_paid_bonus(self):
        with Session(self.engine) as db:
            self.assertTrue(bonus.record_local_activation(db,10,1,NOW));db.rollback()
        self.assertTrue(self.activate());payment=self.payment()
        with Session(self.engine) as db:
            self.assertEqual(bonus.confirm_local_payment(db,payment,1,NOW)['bono_dias'],45);db.rollback()
        self.assertEqual(self.confirm(payment)['bono_dias'],45)

    def test_concurrent_confirmations_only_apply_once(self):
        self.activate();payment=self.payment()
        with ThreadPoolExecutor(max_workers=2) as pool:
            results=list(pool.map(lambda _:self.confirm(payment),range(2)))
        self.assertEqual(results[0],results[1])
        with self.engine.connect() as db:
            self.assertEqual(db.execute(text("SELECT SUM(bono_dias) FROM historial_pagos")).scalar_one(),45)

    def test_concurrent_trials_only_create_one_subscription(self):
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(sorted(pool.map(lambda _:self.activate(),range(2))),[False,True])

    def test_owner_selects_branch_and_delegate_cannot_select_another(self):
        with Session(self.engine) as db:
            self.assertEqual(bonus.resolve_subscription_local(db,1),10)
            self.assertEqual(bonus.resolve_subscription_local(db,1,11),11)
            self.assertEqual(bonus.resolve_subscription_local(db,1,None,11),11)
            for args in ((1,20,None),(1,10,11),(2,11,None)):
                with self.assertRaises(PermissionError):bonus.resolve_subscription_local(db,*args)

    def test_old_payment_without_snapshot_requires_review(self):
        self.activate();payment=self.payment(plan=None,duration=None)
        with self.assertRaises(ValueError):self.confirm(payment)

    def test_inactive_local_cannot_pay_or_receive_another_trial(self):
        self.activate();payment=self.payment()
        with self.engine.begin() as db:db.execute(text("UPDATE locales_proveedor SET estado='INACTIVO' WHERE id=10"))
        self.assertFalse(self.activate())
        with self.assertRaises(PermissionError):self.confirm(payment)


if __name__=='__main__':unittest.main()
