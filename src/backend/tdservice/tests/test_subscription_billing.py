from decimal import Decimal
import importlib.util
from pathlib import Path
import unittest


spec = importlib.util.spec_from_file_location(
    "subscription_billing", Path(__file__).parents[1] / "src/tdservice/app/utils/subscription_billing.py"
)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class SubscriptionBillingTests(unittest.TestCase):
    def test_confirmed_premium_totals(self):
        for base, expected in (("4.99", "5.74"), ("24.99", "28.74"), ("39.99", "45.99")):
            with self.subTest(base=base):
                self.assertEqual(module.subscription_total(Decimal(base)), Decimal(expected))

    def test_free_and_rounding(self):
        self.assertEqual(module.subscription_total(Decimal("0")), Decimal("0.00"))
        self.assertEqual(module.subscription_total(Decimal("0.10")), Decimal("0.12"))

    def test_invalid_amounts(self):
        for value in ("-1", "NaN", "Infinity"):
            with self.assertRaises(ValueError):
                module.subscription_total(Decimal(value))


if __name__ == "__main__":
    unittest.main()
