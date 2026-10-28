from datetime import date, timedelta
import unittest

import importlib.util
from pathlib import Path

# Carga la regla pura sin iniciar la API ni requerir credenciales de servicios.
spec = importlib.util.spec_from_file_location(
    "activity_date", Path(__file__).parents[1] / "src/tdservice/app/utils/activity_date.py"
)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
validate_activity_date = module.validate_activity_date


class ActivityDateTests(unittest.TestCase):
    def test_natural_requires_date_after_birth(self):
        for activity in (date(1990, 1, 1), date(1989, 1, 1)):
            with self.assertRaises(ValueError):
                validate_activity_date(activity, date(1990, 1, 1), True)
        validate_activity_date(date(2020, 1, 1), date(1990, 1, 1), True)

    def test_company_can_predate_representative(self):
        validate_activity_date(date(1950, 1, 1), date(1990, 1, 1), False)

    def test_future_is_invalid_for_both_types(self):
        for natural in (True, False):
            with self.assertRaises(ValueError):
                validate_activity_date(date.today() + timedelta(days=1), None, natural)


if __name__ == "__main__":
    unittest.main()
