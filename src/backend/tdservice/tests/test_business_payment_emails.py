import unittest
from unittest.mock import patch

import test_business_email_verification  # Configura el entorno local de pruebas.
from tdservice.app.services import business_registration_email as mail


class BusinessPaymentEmailTests(unittest.TestCase):
    def test_payment_confirmation_keeps_details_safe_and_returns_delivery_result(self):
        with patch.object(mail.EmailService, "send_plain_email", return_value=True) as send:
            result = mail.send_business_registration_email(
                "comercio@example.com", "payment_confirmed",
                details=(("Negocio", '<script>alert("x")</script>'), ("Pago", "SIM-123")),
            )
        self.assertTrue(result)
        message = send.call_args.kwargs
        self.assertTrue(message["subject"].startswith("tienda bolsillo | "))
        self.assertIn("SIM-123", message["html_body"])
        self.assertIn('&lt;script&gt;', message["html_body"])
        self.assertNotIn("<script>", message["html_body"])
        self.assertIn('<script>alert("x")</script>', message["text_body"])
        self.assertTrue(message["inline_logo"])
        self.assertIn('style="text-align:center"><img', message["html_body"])
        self.assertIn('margin:24px 0 10px;text-align:center', message["html_body"])
        self.assertIn("correo y la contraseña que registraste", message["text_body"])
        self.assertIn("#web/descargar-app", message["text_body"])

    def test_new_notices_use_their_actual_next_step(self):
        expected = {
            "payment_pending": ("revisará", "#suscripciones"),
            "renewal_10_days": ("10 días", "#suscripciones"),
            "renewal_5_days": ("5 días", "#suscripciones"),
            "renewal_1_day": ("24 horas", "#suscripciones"),
            "delivery_confirmed": ("confirmación de recepción", "#web/descargar-app"),
        }
        with patch.object(mail.EmailService, "send_plain_email", return_value=True) as send:
            for event, (text, destination) in expected.items():
                with self.subTest(event=event):
                    self.assertTrue(mail.send_business_registration_email("comercio@example.com", event))
                    message = send.call_args.kwargs
                    self.assertIn(text, message["text_body"])
                    self.assertIn(destination, message["text_body"])
                    self.assertNotIn("Apple Store", message["text_body"])

    def test_original_renewal_messages_stay_unchanged(self):
        expected = {
            "renewal_10_days": (
                "Aviso preventivo de renovación de tu plan",
                "Tu plan de Mi Negocio vence en 10 días. Consulta la fecha y las opciones "
                "disponibles para renovarlo antes del vencimiento y continuar ofertando.",
            ),
            "renewal_5_days": (
                "Aviso urgente de renovación de tu plan",
                "Tu plan de Mi Negocio vence en 5 días. Revisa las opciones de renovación. "
                "Cuando venza, necesitarás renovar el plan para seguir ofertando.",
            ),
            "renewal_1_day": (
                "Aviso final de renovación de tu plan",
                "Tu plan de Mi Negocio vence en 24 horas. Al vencer podrás recibir solicitudes, "
                "pero necesitarás renovar el plan para ofertar. La participación se habilitará "
                "cuando se confirme el pago de la renovación.",
            ),
        }
        with patch.object(mail.EmailService, "send_plain_email", return_value=True) as send:
            for event, (subject, body) in expected.items():
                with self.subTest(event=event):
                    self.assertTrue(mail.send_business_registration_email("comercio@example.com", event))
                    message = send.call_args.kwargs
                    self.assertEqual(message["subject"], f"tienda bolsillo | {subject}")
                    self.assertIn(body, message["text_body"])
                    self.assertIn("Revisar y renovar plan", message["text_body"])
                    self.assertIn("#suscripciones", message["text_body"])

    def test_smtp_rejection_or_failure_is_reported(self):
        with patch.object(mail.EmailService, "send_plain_email", return_value=False):
            self.assertFalse(mail.send_business_registration_email("comercio@example.com", "payment_pending"))
        with patch.object(mail.EmailService, "send_plain_email", side_effect=RuntimeError("smtp down")):
            self.assertFalse(mail.send_business_registration_email("comercio@example.com", "payment_confirmed"))


if __name__ == "__main__":
    unittest.main()
