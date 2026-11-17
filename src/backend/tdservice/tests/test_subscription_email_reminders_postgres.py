"""Integration tests, restricted to the QA runner's disposable localhost clone."""
import unittest
from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime, timedelta
from unittest.mock import patch
import test_observations_delivery_postgres as registration

@unittest.skipUnless(registration.ENABLED, 'Requires disposable local tb_observations_* clone')
class SubscriptionEmailTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        registration.ObservationsDeliveryTests.setUpClass.__func__(cls)

    def setUp(self):
        registration.ObservationsDeliveryTests.setUp(self)
        from tdservice.app.models import Proveedor, LocalProveedor, Plan, SuscripcionNegocio
        from tdservice.app.models.BusinessEmailOutbox import BusinessEmailOutbox as Notice
        from tdservice.app.models.enums import EstadoProveedorEnum, EstadoSuscripcionEnum, TipoLocalEnum
        from sqlalchemy import delete, text
        from tdservice.app.services import subscription_email_reminders as reminders
        self.reminders=reminders
        self.now=datetime(2026,11,17,12)
        self.subscription_ids=[];self.locals=[]
        with self.Session() as db:
            db.execute(delete(Notice))
            db.execute(text("UPDATE suscripciones SET estado='CANCELADA'"))
            db.get(Proveedor,self.pid).estado=EstadoProveedorEnum.ACTIVO
            plans=db.query(Plan).all()
            for i,free in enumerate((False,True)):
                plan=next(p for p in plans if (p.tipo.value=='FREEMIUM')==free)
                local=LocalProveedor(proveedor_id=self.pid,tipo_local=TipoLocalEnum.MATRIZ,
                    codigo_local=f'REM-{self.pid}-{i}',nombre_local=f'Local QA {i}')
                db.add(local);db.flush();self.locals.append(local.id)
                sub=SuscripcionNegocio(proveedor_id=self.pid,local_id=local.id,plan_id=plan.id,
                    estado=EstadoSuscripcionEnum.PERIODO_GRACIA if free else EstadoSuscripcionEnum.ACTIVA,
                    fecha_vencimiento=self.now+timedelta(days=10))
                db.add(sub);db.flush();self.subscription_ids.append(sub.id)
            db.commit()
        self.clock=patch.object(reminders,'business_now',return_value=self.now)
        self.clock.start();self.addCleanup(self.clock.stop)

    def rows(self):
        from tdservice.app.models.BusinessEmailOutbox import BusinessEmailOutbox as Notice
        with self.Session() as db:return db.query(Notice).order_by(Notice.id).all()

    def queue(self):
        with self.Session() as db,db.begin():return self.reminders.create_subscription_email_reminders(db)

    def deadlines(self,days):
        from tdservice.app.models import SuscripcionNegocio
        with self.Session() as db:
            for sid,day in zip(self.subscription_ids,days):
                db.get(SuscripcionNegocio,sid).fecha_vencimiento=self.now+timedelta(days=day)
            db.commit()

    def dispatch(self,side_effect=None):
        from tdservice.app.services.business_email_outbox import dispatch_business_emails
        with patch('tdservice.app.services.email_service.EmailService.send_plain_email',return_value=True,side_effect=side_effect) as send:
            dispatch_business_emails()
            return send.call_args_list

    def test_all_thresholds_both_periods_restart_and_persistence(self):
        for day in (10,7,3,1):
            self.deadlines((day,day));self.assertEqual(self.queue(),2);self.assertEqual(self.queue(),0)
            calls=self.dispatch();self.assertEqual(len(calls),2);self.assertEqual(self.dispatch(),[])
            for call in calls:
                self.assertIn('America/Guayaquil',call.kwargs['text_body'])
                self.assertIn('Local QA',call.kwargs['text_body'])
                self.assertIn('#aviso/',call.kwargs['text_body'])
                self.assertEqual(call.kwargs['to_email'],self.owner_email)
        rows=self.rows();self.assertEqual(len(rows),8)
        self.assertEqual({r.umbral for r in rows},{10,7,3,1})
        self.assertEqual({r.periodo for r in rows},{'paid','trial'})
        self.assertTrue(all(r.status=='sent' for r in rows))
        self.assertTrue(all([a['outcome'] for a in r.attempts]==['started','sent'] for r in rows))

    def test_distinct_locals_and_new_deadline_suppresses_old_notice(self):
        self.deadlines((10,7));self.assertEqual(self.queue(),2)
        self.deadlines((7,3));self.assertEqual(self.dispatch(),[])
        self.assertTrue(all(r.status=='failed' and r.attempts[-1]['outcome']=='obsolete' for r in self.rows()))
        self.assertEqual(self.queue(),2);self.assertEqual(len(self.dispatch()),2)
        rows=self.rows();self.assertEqual(len(rows),4)
        self.assertEqual({r.local_id for r in rows},set(self.locals))
        self.assertEqual({r.umbral for r in rows if r.status=='sent'},{7,3})

    def test_cancellation_prevents_delivery(self):
        from tdservice.app.models import SuscripcionNegocio
        from tdservice.app.models.enums import EstadoSuscripcionEnum
        self.assertEqual(self.queue(),2)
        with self.Session() as db:
            for sid in self.subscription_ids:db.get(SuscripcionNegocio,sid).estado=EstadoSuscripcionEnum.CANCELADA
            db.commit()
        self.assertEqual(self.dispatch(),[]);self.assertEqual(self.queue(),0)

    def test_changed_or_unverified_recipient_prevents_delivery(self):
        from tdservice.app.models import Usuario
        self.queue()
        with self.Session() as db:
            db.get(Usuario,self.uid[1]).email='changed@example.invalid';db.commit()
        self.assertEqual(self.dispatch(),[])
        with self.Session() as db:
            db.get(Usuario,self.uid[1]).email_verified=False;db.commit()
        self.assertEqual(self.queue(),0)

    def test_safe_retry_persists_and_uncertain_does_not_resend(self):
        from tdservice.app.services.email_service import DurableEmailError
        from tdservice.app.models.BusinessEmailOutbox import BusinessEmailOutbox as Notice
        self.assertEqual(self.queue(),2)
        self.dispatch([DurableEmailError('safe_retry','connection_not_opened'),DurableEmailError('uncertain','acceptance_unknown')])
        rows=self.rows();self.assertEqual([r.status for r in rows],['pending','uncertain'])
        with self.Session() as db:
            db.get(Notice,rows[0].id).next_attempt_at=datetime.now(UTC)-timedelta(seconds=1);db.commit()
        self.assertEqual(len(self.dispatch()),1)
        self.assertEqual([r.status for r in self.rows()],['sent','uncertain'])
        self.assertEqual(self.queue(),0);self.assertEqual(self.dispatch(),[])

    def test_concurrent_schedulers_and_dispatchers_claim_once(self):
        with ThreadPoolExecutor(2) as pool:self.assertEqual(sum(pool.map(lambda _:self.queue(),range(2))),2)
        from tdservice.app.services.business_email_outbox import dispatch_business_emails
        with patch('tdservice.app.services.email_service.EmailService.send_plain_email',return_value=True) as send:
            with ThreadPoolExecutor(2) as pool:list(pool.map(lambda _:dispatch_business_emails(),range(2)))
            self.assertEqual(send.call_count,2)
        self.assertEqual(len(self.rows()),2)

    def test_no_extra_thresholds_expired_or_missing_deadline(self):
        from tdservice.app.models import SuscripcionNegocio
        for day in (11,9,8,6,5,4,2,0,-1):
            self.deadlines((day,day));self.assertEqual(self.queue(),0)
        with self.Session() as db:
            for sid in self.subscription_ids:db.get(SuscripcionNegocio,sid).fecha_vencimiento=None
            db.commit()
        self.assertEqual(self.queue(),0)

    def test_calendar_days_use_ecuador_when_utc_date_differs(self):
        self.clock.stop()
        actual=self.reminders.business_now(datetime(2026,11,18,4,30,tzinfo=UTC))
        self.assertEqual(actual,datetime(2026,11,17,23,30))
        with self.Session() as db,db.begin():
            self.assertEqual(self.reminders.create_subscription_email_reminders(db,datetime(2026,11,18,4,30,tzinfo=UTC)),2)

    def test_notice_link_is_owner_bound_and_returns_target_local(self):
        from tdservice.app.services.email_notice_links import notice_reference,resolve_notice
        from fastapi import HTTPException
        self.queue();row=self.rows()[1];reference=notice_reference(row)
        with self.Session() as db:
            result=resolve_notice(db,reference,self.uid[1])
            self.assertEqual(result['section'],'suscripciones');self.assertEqual(result['local_id'],self.locals[1])
            with self.assertRaises(HTTPException) as error:resolve_notice(db,reference,self.uid[2])
            self.assertEqual(error.exception.status_code,403)

    def test_retry_after_threshold_day_does_not_send_late_reminder(self):
        from tdservice.app.services.email_service import DurableEmailError
        from tdservice.app.models.BusinessEmailOutbox import BusinessEmailOutbox as Notice
        self.queue();self.dispatch(DurableEmailError('safe_retry','connection_not_opened'))
        with self.Session() as db:
            for row in db.query(Notice):row.next_attempt_at=datetime.now(UTC)-timedelta(seconds=1)
            db.commit()
        self.reminders.business_now.return_value=self.now+timedelta(days=1)
        self.assertEqual(self.dispatch(),[])
        self.assertTrue(all(r.attempts[-1]['outcome']=='obsolete' for r in self.rows()))

    def test_existing_worker_enqueues_email_without_new_scheduler(self):
        from tdservice.app.jobs.subscription_reminders_job import _process_reminders
        _process_reminders()
        # The worker's email clock is controlled independently of the server host clock.
        self.assertEqual(len(self.rows()),2)
        _process_reminders();self.assertEqual(len(self.rows()),2)
