import importlib.util
from pathlib import Path
import unittest

from pydantic import ValidationError


spec = importlib.util.spec_from_file_location(
    "signup_usuario", Path(__file__).parents[1] / "src/tdservice/app/schemas/request/usuario.py"
)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
UsuarioCreateRequest = module.UsuarioCreateRequest


class SignupPasswordTests(unittest.TestCase):
    def signup(self, password):
        return UsuarioCreateRequest(
            email="registro@example.com", password=password,
            acepta_terminos=True, acepta_uso_datos=True,
        )

    def test_whitespace_only_is_rejected(self):
        for password in (" " * 8, " " * 128, "\t" * 8, "\u00a0" * 8):
            with self.subTest(password=repr(password)):
                with self.assertRaisesRegex(ValidationError, "únicamente espacios"):
                    self.signup(password)

    def test_valid_password_is_preserved_exactly(self):
        password = "  Prueba123!  "
        self.assertEqual(self.signup(password).password, password)

    def test_length_limits_still_apply(self):
        for password in ("a" * 7, "a" * 129):
            with self.assertRaises(ValidationError):
                self.signup(password)
        for password in ("a" * 8, "a" * 128):
            self.assertEqual(self.signup(password).password, password)


if __name__ == "__main__":
    unittest.main()
