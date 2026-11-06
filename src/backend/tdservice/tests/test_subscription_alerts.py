import ast
from datetime import datetime, timedelta
from enum import Enum
import importlib.util
from math import ceil
from pathlib import Path
import unittest

from sqlalchemy import create_engine, text
from sqlalchemy.orm import Session

app = Path(__file__).parents[1] / "src/tdservice/app"
spec = importlib.util.spec_from_file_location("subscription_alerts", app / "utils/subscription_alerts.py")
alerts = importlib.util.module_from_spec(spec)
spec.loader.exec_module(alerts)
NOW = datetime(2026, 11, 6, 12)


class SubscriptionAlertsTests(unittest.TestCase):
    def test_warning_thresholds_and_expiration(self):
        for days in (10, 5, 3, 2, 1):
            remaining, threshold, message = alerts.subscription_warning(NOW+timedelta(days=days), True, NOW)
            self.assertEqual((remaining, threshold), (days, days))
            self.assertIn("Contrata un plan", message)
        self.assertEqual(alerts.subscription_warning(NOW+timedelta(days=11), True, NOW), (11, None, None))
        self.assertEqual(alerts.subscription_warning(None, True, NOW), (None, None, None))
        self.assertIn("terminó", alerts.subscription_warning(NOW, True, NOW)[2])

    def test_45_days_and_last_partial_day_are_not_rounded_down(self):
        self.assertEqual(alerts.subscription_warning(NOW+timedelta(days=45), True, NOW)[0], 45)
        self.assertEqual(alerts.subscription_warning(NOW+timedelta(seconds=1), True, NOW)[0], 1)
        self.assertEqual(alerts.subscription_warning(NOW-timedelta(seconds=1), True, NOW)[0], 0)
        self.assertEqual(alerts.subscription_warning(NOW+timedelta(days=4), True, NOW)[1], 5)

    def test_reminders_persist_once_per_threshold_and_new_expiration(self):
        engine = create_engine("sqlite://")
        with engine.begin() as db:
            for sql in (
                "CREATE TABLE planes(id INTEGER PRIMARY KEY,tipo TEXT)",
                "CREATE TABLE usuarios(id INTEGER PRIMARY KEY,estado TEXT)",
                "CREATE TABLE proveedores(id INTEGER PRIMARY KEY,usuario_id INTEGER,estado TEXT)",
                "CREATE TABLE locales_proveedor(id INTEGER PRIMARY KEY,proveedor_id INTEGER,nombre_local TEXT,estado TEXT)",
                "CREATE TABLE suscripciones(id INTEGER PRIMARY KEY,local_id INTEGER,proveedor_id INTEGER,plan_id INTEGER,estado TEXT,fecha_vencimiento TIMESTAMP)",
                "CREATE TABLE avisos_suscripcion(suscripcion_id INTEGER,fecha_vencimiento TIMESTAMP,umbral INTEGER,PRIMARY KEY(suscripcion_id,fecha_vencimiento,umbral))",
                "CREATE TABLE notificaciones(id INTEGER PRIMARY KEY,usuario_id INTEGER,title TEXT,body TEXT,type TEXT,is_read BOOLEAN,es_finalizada BOOLEAN,created_at TIMESTAMP)",
                "INSERT INTO planes VALUES (1,'FREEMIUM')",
                "INSERT INTO usuarios VALUES (1,'ACTIVO')",
                "INSERT INTO proveedores VALUES (1,1,'ACTIVO')",
                "INSERT INTO locales_proveedor VALUES (10,1,'Matriz','ACTIVO')",
                "INSERT INTO suscripciones VALUES (1,10,1,1,'ACTIVA','2026-11-16 12:00:00')",
            ):
                db.execute(text(sql))
        with Session(engine) as db, db.begin():
            self.assertEqual(alerts.create_subscription_reminders(db, NOW), 1)
            self.assertEqual(alerts.create_subscription_reminders(db, NOW), 0)
            for days_passed in (5, 7, 8, 9, 10):
                self.assertEqual(alerts.create_subscription_reminders(db, NOW+timedelta(days=days_passed)), 1)
            self.assertEqual(alerts.create_subscription_reminders(db, NOW+timedelta(days=11)), 0)
            self.assertEqual(db.execute(text("SELECT COUNT(*) FROM notificaciones")).scalar_one(),6)
            db.execute(text("UPDATE suscripciones SET fecha_vencimiento='2026-12-16 12:00:00'"))
            self.assertEqual(alerts.create_subscription_reminders(db, datetime(2026,12,6,12)),1)
        engine.dispose()

    def test_expired_pending_cancelled_and_missing_deadline_cannot_offer(self):
        class State(str, Enum):
            ACTIVA='ACTIVA'
            PERIODO_GRACIA='PERIODO_GRACIA'
            PENDIENTE_PAGO='PENDIENTE_PAGO'
            VENCIDA='VENCIDA'
            CANCELADA='CANCELADA'
        class Clock(datetime):
            @classmethod
            def now(cls): return NOW
        source=ast.parse((app/'models/Suscripcion.py').read_text(encoding='utf-8'))
        model=next(n for n in source.body if isinstance(n,ast.ClassDef) and n.name=='SuscripcionNegocio')
        methods=[n for n in model.body if isinstance(n,ast.FunctionDef)]
        cls=ast.ClassDef(name='Subscription',bases=[],keywords=[],body=methods,decorator_list=[])
        namespace={'datetime':Clock,'EstadoSuscripcionEnum':State,'ceil':ceil}
        exec(compile(ast.fix_missing_locations(ast.Module(body=[cls],type_ignores=[])),'Suscripcion.py','exec'),namespace)
        sub=namespace['Subscription']()
        for state in (State.ACTIVA,State.PERIODO_GRACIA,State.PENDIENTE_PAGO):
            sub.estado=state
            sub.fecha_vencimiento=NOW+timedelta(days=45)
            self.assertTrue(sub.permite_ofertar)
            self.assertEqual(sub.dias_restantes,45)
            sub.fecha_vencimiento=NOW
            self.assertFalse(sub.permite_ofertar)
            self.assertEqual(sub.estado_efectivo,State.VENCIDA)
            sub.fecha_vencimiento=None
            self.assertFalse(sub.permite_ofertar)
        sub.estado=State.CANCELADA
        sub.fecha_vencimiento=NOW+timedelta(days=10)
        self.assertFalse(sub.permite_ofertar)


if __name__=='__main__':
    unittest.main()
