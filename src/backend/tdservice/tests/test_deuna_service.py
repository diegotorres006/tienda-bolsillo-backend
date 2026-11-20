from decimal import Decimal
import unittest

from tdservice.app.services.deuna_service import DeunaService


class DeunaContractTests(unittest.TestCase):
    def test_provider_states_are_normalized_without_approving_authorized(self):
        cases = {
            "pending": "PENDING",
            "authorized": "PENDING",
            "processed": "APPROVED",
            "denied": "REJECTED",
            "voided": "CANCELLED",
            "expired": "EXPIRED",
        }
        for provider, expected in cases.items():
            with self.subTest(provider=provider):
                self.assertEqual(
                    DeunaService.normalize_status({"order": {"payment": {"data": {"status": provider}}}})[0],
                    expected,
                )

    def test_confirmation_rejects_reference_amount_or_currency_mismatch(self):
        valid = {
            "order": {
                "order_id": "SUB-40-A1B2C3D4",
                "currency": "USD",
                "total_amount": 574,
            }
        }
        DeunaService.validate_confirmation(valid, "SUB-40-A1B2C3D4", Decimal("5.74"), "USD")
        for field, value in (
            ("order_id", "SUB-41-FFFFFFFF"),
            ("currency", "EUR"),
            ("total_amount", 575),
        ):
            payload = {"order": dict(valid["order"], **{field: value})}
            with self.subTest(field=field), self.assertRaises(ValueError):
                DeunaService.validate_confirmation(payload, "SUB-40-A1B2C3D4", Decimal("5.74"), "USD")

    def test_only_provider_links_are_accepted(self):
        self.assertEqual(
            DeunaService.validate_deeplink("https://api.sandbox.deuna.io/payment-links/test"),
            "https://api.sandbox.deuna.io/payment-links/test",
        )
        for value in ("http://deuna.io/pay", "https://deuna.io.evil.test/pay", "javascript:alert(1)"):
            with self.subTest(value=value), self.assertRaises(ValueError):
                DeunaService.validate_deeplink(value)

    def test_confirmation_checks_all_present_contract_fields_in_both_shapes(self):
        reference = "SUB-40-A1B2C3D4"
        amount = Decimal("5.74")
        root = {"internalTransactionReference": reference, "currency": "usd", "amount": "5.74"}
        order = {"order_id": reference, "currency": "USD", "total_amount": 574}
        for valid in ({}, root, {"order": order}, {**root, "order": order}):
            DeunaService.validate_confirmation(valid, reference, amount, "USD")
        for invalid in (
            {**root, "order": {**order, "total_amount": 0}},
            {**root, "amount": "0", "order": order},
            {**root, "order": {**order, "total_amount": None}},
            {**root, "order": {**order, "order_id": ""}},
            {**root, "currency": "EUR", "order": order},
        ):
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                DeunaService.validate_confirmation(invalid, reference, amount, "USD")


if __name__ == "__main__":
    unittest.main()
