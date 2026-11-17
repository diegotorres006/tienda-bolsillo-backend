"""Run on a disposable PostgreSQL clone named tb_observations_*. Never on VPN/production."""
import os
import json
import threading
import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime, timedelta
from uuid import uuid4
from unittest.mock import Mock, patch
import requests

ENABLED=os.getenv('DB_NAME','').startswith('tb_observations_') and os.getenv('DB_HOST') in ('127.0.0.1','localhost')

@unittest.skipUnless(ENABLED,'Requires disposable local tb_observations_* PostgreSQL clone')
class ObservationsDeliveryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        from fastapi.testclient import TestClient
        from tdservice import app
        from tdservice.app.core.database import SessionLocal
        cls.Session=SessionLocal
        cls.client=TestClient(app,raise_server_exceptions=False)

    def setUp(self):
        from tdservice.app.models import Usuario, UsuarioRol, Proveedor, SolicitudActualizacionIdentidad, Documento
        from tdservice.app.models.enums import RolUsuarioEnum, EstadoUsuarioEnum, TipoDocumentoEnum
        from tdservice.app.core.security import create_access_token
        self.uid=[];self.headers=[];run=uuid4().hex[:10]
        with self.Session() as db:
            for i in range(3):
                u=Usuario(email=f'qa.{run}.{i}@example.invalid',password_hash='unusable-test-hash',estado=EstadoUsuarioEnum.ACTIVO,email_verified=True)
                u.roles=[UsuarioRol(rol=RolUsuarioEnum.ADMIN_PLATAFORMA if i==0 else RolUsuarioEnum.PROVEEDOR,activo=True)]
                db.add(u);db.flush();self.uid.append(u.id)
                self.headers.append({'Authorization':'Bearer '+create_access_token({'sub':str(u.id)})})
                if i==1:self.owner_email=u.email
                if i:
                    db.add(Proveedor(usuario_id=u.id,codigo_proveedor=f'QA-{run}-{i}',nombre_comercial=f'Negocio QA {i}',razon_social='Datos aprobados intactos'))
            db.flush()
            prov=db.query(Proveedor).filter_by(usuario_id=self.uid[1]).one();self.pid=prov.id
            sol=SolicitudActualizacionIdentidad(proveedor_id=prov.id,pre_ruc='0102950006001',pre_razon_social='Nombre propuesto',es_registro_inicial=True)
            db.add(sol);db.flush();self.sid=sol.id
            doc=Documento(proveedor_id=prov.id,solicitud_actualizacion_id=sol.id,tipo_documento=TipoDocumentoEnum.RUC_DOC,
                nombre_archivo='RUC-original-QA.pdf',contenido_pdf=b'%PDF-1.4\noriginal',mime_type='application/pdf',orden=1)
            db.add(doc);db.flush();self.doc=doc.id
            other_doc=Documento(proveedor_id=prov.id,solicitud_actualizacion_id=sol.id,tipo_documento=TipoDocumentoEnum.COPIA_CEDULA,
                nombre_archivo='Documento-aprobado-QA.pdf',contenido_pdf=b'%PDF-1.4\naprobado intacto',mime_type='application/pdf',orden=2)
            db.add(other_doc);db.flush();self.approved_doc=other_doc.id
            db.commit()

    def observe(self):
        return self.client.post(f'/api/admin/crm/solicitudes/{self.sid}/revisar-campos',headers=self.headers[0],
            json={'campos':{f'doc_{self.doc}':{'estado':'OBSERVADO','motivo':'QA: adjunta una copia legible del documento RUC.'}}})

    def own(self,who=1):
        r=self.client.get('/api/identity-updates/my/provider',headers=self.headers[who]);self.assertEqual(r.status_code,200,r.text)
        return r.json()

    def correction(self,version=None,who=1,extra=None):
        data={'version':version or self.own()[0]['correccion_pendiente']['version'],**(extra or {})}
        return self.client.post(f'/api/identity-updates/my/provider/{self.sid}/correcciones',headers=self.headers[who],data=data,
            files={f'doc_{self.doc}':('RUC-corregido-QA.pdf',b'%PDF-1.4\ncorregido','application/pdf')})

    def notice(self):
        from tdservice.app.models.BusinessEmailOutbox import BusinessEmailOutbox
        with self.Session() as db:
            row=db.query(BusinessEmailOutbox).filter_by(solicitud_id=self.sid,event='observed').one()
            return row.id,row.status,row.attempts

    def test_observation_persisted_and_repeat_is_idempotent(self):
        from sqlalchemy import text
        r=self.observe();self.assertEqual(r.status_code,200,r.text)
        self.assertEqual(self.observe().status_code,200)
        with self.Session() as db:
            row=db.execute(text('SELECT crm_estado,historial_json,revisado_por_usuario_id,updated_at FROM crm_solicitud_seguimiento WHERE solicitud_id=:id'),{'id':self.sid}).mappings().one()
            self.assertEqual(row['crm_estado'],'OBSERVADA');self.assertEqual(len(row['historial_json']),1)
            self.assertEqual(row['revisado_por_usuario_id'],self.uid[0]);self.assertIsNotNone(row['updated_at'])
        self.assertEqual(self.notice()[1],'pending')

    def test_permissions_foreign_data_and_closed_session(self):
        self.assertEqual(self.client.post(f'/api/admin/crm/solicitudes/{self.sid}/revisar-campos',headers=self.headers[1],json={'campos':{}}).status_code,403)
        self.assertIn(self.client.get('/api/identity-updates/my/provider').status_code,(401,403))
        self.assertEqual(self.own(2),[])
        self.assertEqual(self.observe().status_code,200)
        self.assertEqual(self.correction(who=2).status_code,404)
        self.assertEqual(self.client.get('/api/email-notices/admin',headers=self.headers[1]).status_code,403)
        self.assertEqual(self.client.get('/api/email-notices/my',headers=self.headers[2]).json(),[])

    def test_only_observed_fields_can_change_and_resend_is_not_approval(self):
        from sqlalchemy import text
        from tdservice.app.models import Proveedor, SolicitudActualizacionIdentidad
        self.assertEqual(self.observe().status_code,200)
        before=self.own()[0];version=before['correccion_pendiente']['version']
        self.assertEqual(self.correction(extra={'razon_social':'intento prohibido'}).status_code,422)
        approval=self.client.post(f'/api/identity-updates/admin/{self.sid}/approve',headers=self.headers[0])
        self.assertNotEqual(approval.status_code,200)
        r=self.correction(version);self.assertEqual(r.status_code,204,r.text)
        self.assertEqual(self.correction(version).status_code,409)
        after=self.own()[0];self.assertIsNone(after['correccion_pendiente']);self.assertEqual(after['estado'],'PENDIENTE')
        self.assertEqual(len(after['historial']),2)
        archived=self.client.get(f'/api/identity-updates/admin/{self.sid}/document-versions',headers=self.headers[0])
        self.assertEqual(archived.status_code,200);self.assertEqual(len(archived.json()),1)
        vid=archived.json()[0]['id']
        previous=self.client.get(f'/api/identity-updates/admin/{self.sid}/document-version/{vid}',headers=self.headers[0])
        self.assertEqual(previous.content,b'%PDF-1.4\noriginal')
        self.assertEqual(self.client.get(f'/api/identity-updates/admin/{self.sid}/document-version/{vid}',headers=self.headers[2]).status_code,403)
        self.assertEqual(self.client.get(f'/api/identity-updates/admin/{self.sid+1000}/document-version/{vid}',headers=self.headers[0]).status_code,404)
        self.assertEqual(next(d for d in after['documentos'] if d['id']==self.doc)['nombre_archivo'],'RUC-corregido-QA.pdf')
        self.assertEqual(next(d for d in after['documentos'] if d['id']==self.approved_doc)['nombre_archivo'],'Documento-aprobado-QA.pdf')
        with self.Session() as db:
            p=db.get(Proveedor,self.pid);self.assertEqual(p.razon_social,'Datos aprobados intactos');self.assertNotEqual(p.estado.value,'ACTIVO')
            history=db.execute(text('SELECT historial_json FROM crm_solicitud_seguimiento WHERE solicitud_id=:id'),{'id':self.sid}).scalar_one()
            self.assertEqual(history[-1]['accion'],'Reenvío de correcciones');self.assertTrue(history[-1]['cambios'])

    def test_concurrent_resend_only_one_commits(self):
        self.observe();version=self.own()[0]['correccion_pendiente']['version']
        with ThreadPoolExecutor(2) as pool:codes=list(pool.map(lambda _:self.correction(version).status_code,range(2)))
        self.assertEqual(sorted(codes),[204,409])
        self.assertEqual(len(self.own()[0]['historial']),2)

    def test_closed_request_cannot_receive_new_observations(self):
        from tdservice.app.models import SolicitudActualizacionIdentidad
        from tdservice.app.models.enums import EstadoSolicitudActualizacionEnum
        with self.Session() as db:
            db.get(SolicitudActualizacionIdentidad,self.sid).estado=EstadoSolicitudActualizacionEnum.APROBADO;db.commit()
        self.assertEqual(self.observe().status_code,409)

    def test_transaction_rollback_preserves_consistency(self):
        from sqlalchemy import text
        with patch('tdservice.app.api.v1.crm.enqueue_business_email',side_effect=RuntimeError('simulated transaction failure')):
            self.assertEqual(self.observe().status_code,500)
        with self.Session() as db:
            self.assertEqual(db.execute(text('SELECT count(*) FROM crm_solicitud_seguimiento WHERE solicitud_id=:id'),{'id':self.sid}).scalar_one(),0)

    def test_failed_mail_preserves_observation_and_retry_uses_same_notice(self):
        from tdservice.app.services.business_email_outbox import dispatch_business_emails
        self.assertEqual(self.observe().status_code,200)
        with patch('requests.post',return_value=Mock(status_code=400)):
            dispatch_business_emails(200)
        nid,status,attempts=self.notice();self.assertEqual(status,'failed')
        self.assertEqual(attempts[-1]['reason'],'provider_http_400')
        self.assertIsNotNone(self.own()[0]['correccion_pendiente'])
        body={'reason':'QA: configuración del remitente corregida'}
        self.assertEqual(self.client.post(f'/api/email-notices/admin/{nid}/retry',headers=self.headers[0],json=body).status_code,204)
        with patch('requests.post',return_value=Mock(status_code=200,json=lambda:{'data':{'succeeded':1,'email_id':'qa-provider-reference'}})):
            dispatch_business_emails(200)
        self.assertEqual(self.notice()[0],nid);self.assertEqual(self.notice()[1],'sent')

    def test_timeout_after_acceptance_never_blindly_resends(self):
        from tdservice.app.services.business_email_outbox import dispatch_business_emails
        self.assertEqual(self.observe().status_code,200)
        with patch('requests.post',side_effect=requests.exceptions.ReadTimeout('simulated response loss')) as send:
            dispatch_business_emails(200);first=send.call_count;dispatch_business_emails(200)
            self.assertEqual(send.call_count,first)
        nid,status,_=self.notice();self.assertEqual(status,'uncertain')
        self.assertEqual(self.client.post(f'/api/email-notices/admin/{nid}/retry',headers=self.headers[0],json={'reason':'QA: se requiere revisar el proveedor'}).status_code,409)

    def test_worker_recovers_pending_after_restart_and_claims_once(self):
        from tdservice.app.services.business_email_outbox import dispatch_business_emails
        self.assertEqual(self.observe().status_code,200)
        sent=[];lock=threading.Lock()
        def accept(url,**kw):
            with lock:sent.append(kw['json']['subject'])
            time.sleep(.03)
            return Mock(status_code=200,json=lambda:{'data':{'succeeded':1}})
        with patch('requests.post',side_effect=accept):
            with ThreadPoolExecutor(2) as pool:list(pool.map(lambda _:dispatch_business_emails(200),range(2)))
        self.assertEqual(self.notice()[1],'sent')
        self.assertEqual(sum('requiere correcciones' in subject for subject in sent),1)

    def test_interrupted_delivery_becomes_uncertain(self):
        from tdservice.app.models.BusinessEmailOutbox import BusinessEmailOutbox
        from tdservice.app.services.business_email_outbox import dispatch_business_emails
        self.observe();nid,_,_=self.notice()
        with self.Session() as db:
            row=db.get(BusinessEmailOutbox,nid);row.status='sending';row.updated_at=datetime.now(UTC)-timedelta(minutes=6);db.commit()
        with patch('requests.post') as send:
            dispatch_business_emails(200)
        self.assertEqual(self.notice()[1],'uncertain')

    def test_connection_timeout_can_retry_and_accepted_mail_is_not_sent_again(self):
        from tdservice.app.services.business_email_outbox import dispatch_business_emails
        from tdservice.app.models.BusinessEmailOutbox import BusinessEmailOutbox
        self.observe();nid,_,_=self.notice()
        with patch('requests.post',side_effect=requests.exceptions.ConnectTimeout('before connection')):
            dispatch_business_emails(200)
        self.assertEqual(self.notice()[1],'pending')
        with self.Session() as db:
            db.get(BusinessEmailOutbox,nid).next_attempt_at=datetime.now(UTC)-timedelta(seconds=1);db.commit()
        with patch('requests.post',return_value=Mock(status_code=200,json=lambda:{'data':{'succeeded':1,'email_id':'qa-reference'}})) as send:
            dispatch_business_emails(200);calls=send.call_count;dispatch_business_emails(200);self.assertEqual(send.call_count,calls)
        self.assertEqual(self.notice()[1],'sent')
        self.assertEqual(self.client.post(f'/api/email-notices/admin/{nid}/retry',headers=self.headers[0],json={'reason':'QA: no debe reenviar un aviso aceptado'}).status_code,409)

    def test_notice_link_belongs_to_recipient_and_requires_session(self):
        from tdservice.app.services.email_notice_links import notice_reference
        from tdservice.app.models.BusinessEmailOutbox import BusinessEmailOutbox
        self.observe();nid,_,_=self.notice()
        with self.Session() as db:reference=notice_reference(db.get(BusinessEmailOutbox,nid))
        url='/api/email-notices/resolve';body={'reference':reference}
        self.assertIn(self.client.post(url,json=body).status_code,(401,403))
        own=self.client.post(url,json=body,headers=self.headers[1]);self.assertEqual(own.status_code,200,own.text)
        self.assertEqual(own.json(),{'section':'solicitud','solicitud_id':self.sid,'event':'observed'})
        other=self.client.post(url,json=body,headers=self.headers[2]);self.assertEqual(other.status_code,403)
        self.assertNotIn(self.owner_email,other.text)
        access=self.client.get('/api/identity-updates/my/provider',headers={'Authorization':'Bearer '+reference})
        self.assertEqual(access.status_code,401)

    def test_notice_link_expiration_tampering_and_missing_notice(self):
        from tdservice.app.core.security import SECRET_KEY,ALGORITHM
        from tdservice.app.services.email_notice_links import notice_reference
        from tdservice.app.models.BusinessEmailOutbox import BusinessEmailOutbox
        from jose import jwt
        self.observe();nid,_,_=self.notice()
        with self.Session() as db:
            row=db.get(BusinessEmailOutbox,nid);reference=notice_reference(row);key=row.event_key
        expired=jwt.encode({'type':'email_notice','notice_id':nid,'event_key':key,'exp':int((datetime.now(UTC)-timedelta(seconds=1)).timestamp())},SECRET_KEY,algorithm=ALGORITHM)
        missing=jwt.encode({'type':'email_notice','notice_id':nid+100000,'event_key':key,'exp':int((datetime.now(UTC)+timedelta(days=1)).timestamp())},SECRET_KEY,algorithm=ALGORITHM)
        for token,code in ((expired,410),(reference[:-8]+'abcdefgh',400),(missing,404)):
            with self.subTest(code=code):
                r=self.client.post('/api/email-notices/resolve',headers=self.headers[1],json={'reference':token});self.assertEqual(r.status_code,code,r.text)

    def test_notice_is_rendered_with_fragment_reference_not_credentials(self):
        from tdservice.app.services.business_email_outbox import dispatch_business_emails
        self.observe()
        with patch('requests.post',return_value=Mock(status_code=200,json=lambda:{'data':{'succeeded':1}})) as send:
            dispatch_business_emails(200)
        payloads=[c.kwargs['json'] for c in send.call_args_list]
        body=next(p['text_body'] for p in payloads if self.owner_email in p['to'])
        self.assertIn('/#aviso/',body);self.assertNotIn('Bearer',body);self.assertNotIn('unusable-test-hash',body)

    def test_unconfirmed_or_wrong_account_events_cannot_be_queued(self):
        from tdservice.app.services.business_email_outbox import enqueue_business_email
        from tdservice.app.models import Usuario
        with self.Session() as db:
            for recipient,event,sid in ((self.owner_email,'approved',self.sid),('different@example.invalid','request_received',self.sid),(self.owner_email,'observed',self.sid),(self.owner_email,'payment_confirmed',self.sid),(self.owner_email,'renewal_1_day',self.sid)):
                with self.subTest(event=event,recipient=recipient):
                    with self.assertRaises(ValueError):enqueue_business_email(db,self.uid[1],recipient,event,sid)
            with self.assertRaises(ValueError):enqueue_business_email(db,self.uid[2],self.owner_email,'request_received',self.sid)
            db.get(Usuario,self.uid[1]).email_verified=False
            with self.assertRaises(ValueError):enqueue_business_email(db,self.uid[1],self.owner_email,'account_created')
            db.rollback()

    def test_approved_notice_is_queued_by_real_backend_approval(self):
        from tdservice.app.models.BusinessEmailOutbox import BusinessEmailOutbox
        self.observe();self.assertEqual(self.correction().status_code,204)
        response=self.client.post(f'/api/identity-updates/admin/{self.sid}/approve',headers=self.headers[0])
        self.assertEqual(response.status_code,200,response.text);self.assertEqual(response.json()['estado'],'APROBADO')
        with self.Session() as db:
            notices=db.query(BusinessEmailOutbox).filter_by(solicitud_id=self.sid).all()
            approved=[n for n in notices if n.event=='approved'];self.assertEqual(len(approved),1)
            self.assertEqual(approved[0].recipient,self.owner_email)
            self.assertNotIn('payment_confirmed',[n.event for n in notices])

    def test_queue_rollback_and_event_uniqueness(self):
        from tdservice.app.services.business_email_outbox import enqueue_business_email
        from tdservice.app.models.BusinessEmailOutbox import BusinessEmailOutbox
        with self.Session() as db:
            row=enqueue_business_email(db,self.uid[1],self.owner_email,'request_received',self.sid,revision='rollback')
            nid=row.id;db.rollback()
        with self.Session() as db:self.assertIsNone(db.get(BusinessEmailOutbox,nid))
        def queue(_):
            with self.Session() as db:
                n=enqueue_business_email(db,self.uid[1],self.owner_email,'request_received',self.sid,revision='concurrent');db.commit();return n.id
        with ThreadPoolExecutor(2) as pool:ids=list(pool.map(queue,range(2)))
        self.assertEqual(ids[0],ids[1])

if __name__=='__main__':unittest.main(verbosity=2)
