"""Evita volver a sembrar usuarios que EmailStr rechaza antes del login."""
from pathlib import Path
import re
import unittest

from pydantic import EmailStr, TypeAdapter


class CorreosSeederTests(unittest.TestCase):
    def test_correos_ficticios_son_aceptados_por_la_validacion_api(self):
        source = Path(__file__).with_name('create_test_users.sql').read_text(encoding='utf-8')
        emails = set(re.findall(r"'([^'\s]+@[^'\s]+)'", source))
        self.assertEqual(emails, {'cliente@example.com', 'proveedor@example.com'})
        validator = TypeAdapter(EmailStr)
        for email in emails:
            with self.subTest(email=email):
                self.assertEqual(validator.validate_python(email), email)


if __name__ == '__main__':
    unittest.main()
