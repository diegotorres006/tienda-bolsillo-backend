import threading
import os
import unittest
from unittest.mock import Mock,patch
import test_business_email_verification
from tdservice.app.services.email_service import EmailService
from tdservice.app.core.exceptions import SMTPEmailError
from tdservice.app.services.business_email_verification_service import BusinessEmailVerificationService

class EmailPrivacyTests(unittest.TestCase):
    def test_http_portal_is_allowed_only_for_local_development(self):
        from tdservice.app.services.business_registration_email import _portal_link
        with patch.dict(os.environ,{'ENVIRONMENT':'local','BUSINESS_PORTAL_URL':'http://localhost:3000'}):
            self.assertEqual(_portal_link('aviso/ref'),'http://localhost:3000/#aviso/ref')
        for environment,url in (('production','http://localhost:3000'),('local','http://outside.example')):
            with patch.dict(os.environ,{'ENVIRONMENT':environment,'BUSINESS_PORTAL_URL':url}):
                self.assertEqual(_portal_link('aviso/ref'),'https://tiendabolsillo.com/#aviso/ref')

    def test_provider_error_does_not_expose_response_body_in_logs_or_exception(self):
        sender=EmailService();sender.api_url='https://provider.invalid/send';sender.api_key='api-'+'a'*32
        marker='PRIVATE-CODE-AND-CREDENTIAL'
        response=Mock(status_code=400,text=marker)
        with patch('requests.post',return_value=response),self.assertLogs('tdservice.app.services.email_service',level='INFO') as logs:
            with self.assertRaises(SMTPEmailError) as error:sender._send_email_request({'to':['private@example.invalid']})
        self.assertNotIn(marker,str(error.exception))
        for record in logs.records:
            self.assertNotIn(marker,str(record.__dict__))
            self.assertNotIn('private@example.invalid',str(record.__dict__))

    def test_verification_background_error_never_logs_recipient_code_or_raw_exception(self):
        service=BusinessEmailVerificationService();done=threading.Event()
        sender=Mock();sender.send_verification_email.side_effect=RuntimeError('PRIVATE-ERROR-TEXT')
        with patch.object(service,'_get_email_service',return_value=sender),patch.object(service,'_claim_delivery',return_value=True),patch.object(service,'_record_delivery_outcome',side_effect=lambda *args:done.set()):
            with self.assertLogs('tdservice.app.services.business_email_verification_service',level='WARNING') as logs:
                service._dispatch_email_background('private@example.invalid','ab12cd','not-a-real-challenge',None)
                self.assertTrue(done.wait(2))
        for record in logs.records:
            for secret in ('private@example.invalid','ab12cd','PRIVATE-ERROR-TEXT'):
                self.assertNotIn(secret,str(record.__dict__))

if __name__=='__main__':unittest.main()
