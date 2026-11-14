import copy
import unittest
from unittest.mock import patch

from pydantic import ValidationError
from test_business_email_verification import _build_signup_payload
from tdservice.app.schemas.request.proveedor import ProveedorSignupRequest
from tdservice.app.schemas.request.transaccion import CuentaCreateRequest
from tdservice.app.services.email_service import EmailService
import json


class RegistrationValidationTests(unittest.TestCase):
    def test_bank_number_and_holder_validation(self):
        data = _build_signup_payload()["cuentas"][0]
        for value in ("", "0", "0000", "abc123", "123 456", "١٢٣٤", "1" * 31):
            with self.subTest(value=value), self.assertRaises(ValidationError):
                CuentaCreateRequest.model_validate({**data, "numero_cuenta": value})
        for value in ("1", "0" * 29 + "1"):
            self.assertEqual(CuentaCreateRequest.model_validate({**data, "numero_cuenta": value}).numero_cuenta, value)
        for value in ("0102905000", "0000000000", "abcdef1234", "9999999999999"):
            with self.subTest(value=value), self.assertRaises(ValidationError):
                CuentaCreateRequest.model_validate({**data, "ci_ruc": value})
        with self.assertRaises(ValidationError):
            CuentaCreateRequest.model_validate({**data, "nombre_titular": "   "})

    def test_local_names_and_single_matrix_are_required(self):
        payload = _build_signup_payload()
        ProveedorSignupRequest.model_validate(payload)
        for name in ("", "   "):
            bad = copy.deepcopy(payload)
            bad["locales"][0]["nombre_local"] = name
            with self.assertRaises(ValidationError):
                ProveedorSignupRequest.model_validate(bad)
        payload["nombre_comercial"] = "   "
        with self.assertRaises(ValidationError):
            ProveedorSignupRequest.model_validate(payload)
        payload = _build_signup_payload()
        payload["locales"].append(copy.deepcopy(payload["locales"][0]))
        with self.assertRaises(ValidationError):
            ProveedorSignupRequest.model_validate(payload)
        payload["locales"][1].update(tipo_local="SUCURSAL", nombre_local="Sucursal QA")
        ProveedorSignupRequest.model_validate(payload)

    def test_hours_metadata_is_validated_without_breaking_plain_notes(self):
        payload = _build_signup_payload()
        address = payload["locales"][0]["direcciones"][0]
        for start, end in (("18:00", "08:00"), ("08:00", "08:00"), ("24:00", "25:00"), ("8:00", "18:00")):
            address["detalles"] = json.dumps({"TiendaBolsillo": {"horarios": {"week": {"closed": False, "open": start, "close": end}}}})
            with self.subTest(start=start, end=end), self.assertRaises(ValidationError):
                ProveedorSignupRequest.model_validate(payload)
        address["detalles"] = json.dumps({"TiendaBolsillo": {"horarios": {"week": {"closed": False, "open": "00:00", "close": "23:59"}}}})
        ProveedorSignupRequest.model_validate(payload)
        address["detalles"] = "Referencia libre de una dirección anterior"
        ProveedorSignupRequest.model_validate(payload)

    def test_verification_code_is_not_logged(self):
        service = EmailService()
        service.api_key = "api-" + "a" * 32
        service.from_email = "no-responder@example.com"
        service.from_name = "QA"
        with patch.object(service, "_send_email_request", return_value=True), patch("tdservice.app.services.email_service.logger.info") as info:
            service.send_verification_email("registro@example.com", "a1b2c3")
        self.assertNotIn("a1b2c3", str(info.call_args_list))


if __name__ == "__main__":
    unittest.main()
