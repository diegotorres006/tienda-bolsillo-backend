import importlib.util
from pathlib import Path
import sys
import unittest
from decimal import Decimal
from uuid import uuid4

source = Path(__file__).parents[1] / "src/tdservice/app/services/tarjeta_service.py"
spec = importlib.util.spec_from_file_location("tarjeta_service_unit", source)
module = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = module
spec.loader.exec_module(module)

CardGatewayClient = module.CardGatewayClient
detect_card_brand = module.detect_card_brand
luhn_validate = module.luhn_validate


class CardServiceUnitTests(unittest.TestCase):
    def setUp(self):
        self.client = CardGatewayClient()

    def test_luhn_validation(self):
        # Valid Visa test PAN
        self.assertTrue(luhn_validate("4000001234567899"))
        # Invalid test PAN
        self.assertFalse(luhn_validate("4000001234567891"))
        # Too short
        self.assertFalse(luhn_validate("12345"))

    def test_detect_brand(self):
        self.assertEqual(detect_card_brand("4111111111111111"), "VISA")
        self.assertEqual(detect_card_brand("5500000000000004"), "MASTERCARD")
        self.assertEqual(detect_card_brand("378282246310005"), "AMEX")
        self.assertEqual(detect_card_brand("36000000000000"), "DINERS")
        self.assertEqual(detect_card_brand("6011000000000000"), "DISCOVER")

    def test_sandbox_approval(self):
        res = self.client.process_charge(
            reference=uuid4(),
            amount=Decimal("28.75"),
            card_holder="Juan Perez",
            card_number="4000001234567899",
            exp_month=12,
            exp_year=28,
            cvv="123",
        )
        self.assertTrue(res.approved)
        self.assertEqual(res.status, "APPROVED")
        self.assertEqual(res.last_four, "7899")
        self.assertEqual(res.brand, "VISA")
        self.assertTrue(res.auth_code.startswith("AUTH"))

    def test_sandbox_invalid_luhn_rejection(self):
        res = self.client.process_charge(
            reference=uuid4(),
            amount=Decimal("28.75"),
            card_holder="Juan Perez",
            card_number="4000001234567891",
            exp_month=12,
            exp_year=28,
            cvv="123",
        )
        self.assertFalse(res.approved)
        self.assertEqual(res.status, "REJECTED")

    def test_expired_card_rejected(self):
        res = self.client.process_charge(
            reference=uuid4(),
            amount=Decimal("28.75"),
            card_holder="Juan Perez",
            card_number="4000001234567899",
            exp_month=1,
            exp_year=20,  # Expired
            cvv="123",
        )
        self.assertFalse(res.approved)
        self.assertIn("expirada", res.error_message.lower())


if __name__ == "__main__":
    unittest.main()
