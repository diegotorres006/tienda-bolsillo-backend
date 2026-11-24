"""Pruebas de entorno reproducible local (3.9) y configuración/verificador HTTPS pruebas (3.7)."""
from __future__ import annotations

import base64
import importlib.util
import json
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import yaml

ROOT = Path(__file__).resolve().parents[1]


def _load_module(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    sys.modules[name] = mod
    spec.loader.exec_module(mod)
    return mod


class ShortTermBackendInfraTests(unittest.TestCase):
    def test_local_example_env_contains_safe_non_production_defaults(self):
        env_path = ROOT / "src/backend/tdservice/local.example.env"
        self.assertTrue(env_path.is_file())
        parsed = {}
        for line in env_path.read_text(encoding="utf-8").splitlines():
            s = line.strip()
            if not s or s.startswith("#") or "=" not in s:
                continue
            k, v = s.split("=", 1)
            parsed[k.strip()] = v.strip()

        self.assertEqual(parsed["ENVIRONMENT"], "local")
        self.assertEqual(parsed["FIREBASE_ENABLED"], "false")
        self.assertEqual(parsed["BACKGROUND_WORKERS_ENABLED"], "false")
        self.assertEqual(parsed["SEED_ADMIN_ENABLED"], "true")
        self.assertIn("http://localhost:3000", parsed["CORS_ALLOWED_ORIGINS"])
        self.assertEqual(parsed["JWT_SECRET_KEY"], "CHANGE_ME_LOCAL_JWT_SECRET")
        self.assertEqual(parsed["ACCOUNTS_ENCRYPTION_KEY"], "GENERATE_32_BYTE_BASE64_KEY")

    def test_ensure_local_env_generates_unique_keys_and_preserves_existing(self):
        ensure = _load_module("ensure_local_env_mod", ROOT / "scripts/ensure_local_env.py")
        with TemporaryDirectory() as tmp:
            fake_root = Path(tmp)
            svc = fake_root / "src/backend/tdservice"
            svc.mkdir(parents=True)
            shutil.copy2(ROOT / "src/backend/tdservice/local.example.env", svc / "local.example.env")

            target, created = ensure.ensure_local_env(fake_root)
            self.assertTrue(created)
            content1 = target.read_text(encoding="utf-8")
            vals = dict(
                line.split("=", 1)
                for line in content1.splitlines()
                if "=" in line and not line.lstrip().startswith("#")
            )
            self.assertNotEqual(vals["JWT_SECRET_KEY"], "CHANGE_ME_LOCAL_JWT_SECRET")
            self.assertGreaterEqual(len(vals["JWT_SECRET_KEY"]), 32)
            self.assertEqual(len(base64.b64decode(vals["ACCOUNTS_ENCRYPTION_KEY"], validate=True)), 32)
            self.assertEqual(len(base64.b64decode(vals["ACCOUNTS_HMAC_KEY"], validate=True)), 32)

            target2, created2 = ensure.ensure_local_env(fake_root)
            self.assertFalse(created2)
            self.assertEqual(target2.read_text(encoding="utf-8"), content1)

    def test_docker_compose_local_is_valid_and_binds_loopback_8082(self):
        compose_path = ROOT / "docker-compose.local.yml"
        data = yaml.safe_load(compose_path.read_text(encoding="utf-8"))
        self.assertIn("postgres", data["services"])
        self.assertIn("tdservice", data["services"])
        self.assertEqual(data["services"]["postgres"]["image"], "postgres:17")
        self.assertIn("127.0.0.1:8082:8083", data["services"]["tdservice"]["ports"])
        self.assertEqual(data["services"]["tdservice"]["environment"]["DB_HOST"], "postgres")
        self.assertEqual(data["services"]["tdservice"]["environment"]["FIREBASE_ENABLED"], "false")

    def test_staging_https_caddy_and_compose_bundle(self):
        tls_dir = ROOT / "infra/staging-https"
        caddyfile = (tls_dir / "Caddyfile").read_text(encoding="utf-8")
        self.assertIn("Strict-Transport-Security", caddyfile)
        self.assertIn("reverse_proxy", caddyfile)

        compose = yaml.safe_load((tls_dir / "docker-compose.staging-tls.yml").read_text(encoding="utf-8"))
        caddy_svc = compose["services"]["caddy-staging"]
        self.assertIn("80:80", caddy_svc["ports"])
        self.assertIn("443:443", caddy_svc["ports"])

        for sh_file in (
            tls_dir / "apply-staging-https.sh",
            ROOT / "docker/local-db/init-local-db.sh",
            ROOT / "scripts/local-backend.sh",
        ):
            raw = sh_file.read_bytes()
            self.assertNotIn(b"\r\n", raw, f"{sh_file} debe conservar finales LF")

    def test_verify_staging_https_rejects_plain_http_url(self):
        verifier = _load_module("verify_staging_https_mod", ROOT / "scripts/verify_staging_https.py")
        with self.assertRaises(ValueError):
            verifier.check_https_endpoint("http://186.4.240.226:8083")

    def test_verify_staging_https_validates_tls_hsts_cors_with_mock(self):
        verifier = _load_module("verify_staging_https_mod", ROOT / "scripts/verify_staging_https.py")

        class _FakeResp:
            def __init__(self, status: int, headers: dict[str, str], payload: dict):
                self.status = status
                self.headers = headers
                self._raw = json.dumps(payload).encode("utf-8")

            def read(self, n: int = -1) -> bytes:
                return self._raw[:n] if n >= 0 else self._raw

            def __enter__(self):
                return self

            def __exit__(self, *args):
                return False

        def fake_urlopen(req, timeout=8.0):
            if req.get_method() == "GET":
                return _FakeResp(
                    200,
                    {"Strict-Transport-Security": "max-age=31536000; includeSubDomains"},
                    {"ok": True, "status": "operational"},
                )
            return _FakeResp(
                200,
                {"Access-Control-Allow-Origin": "https://pruebas.tiendabolsillo.com"},
                {},
            )

        with (
            patch.object(verifier, "inspect_tls", return_value={"protocol": "TLSv1.3", "days_left": 75}),
            patch.object(verifier.urllib.request, "urlopen", side_effect=fake_urlopen),
        ):
            out = verifier.check_https_endpoint(
                "https://api-pruebas.tiendabolsillo.com",
                origin="https://pruebas.tiendabolsillo.com",
                check_http_redirect=False,
            )

        self.assertTrue(out["health_ok"])
        self.assertEqual(out["cors_allow_origin"], "https://pruebas.tiendabolsillo.com")
        self.assertIn("max-age=31536000", out["hsts"])

    def test_verify_staging_https_requires_hsts_by_default(self):
        verifier = _load_module("verify_staging_https_mod", ROOT / "scripts/verify_staging_https.py")

        class _NoHstsResp:
            status = 200
            headers = {}

            def read(self, n: int = -1) -> bytes:
                return b'{"ok": true}'

            def __enter__(self):
                return self

            def __exit__(self, *args):
                return False

        with (
            patch.object(verifier, "inspect_tls", return_value={"protocol": "TLSv1.3", "days_left": 75}),
            patch.object(verifier.urllib.request, "urlopen", return_value=_NoHstsResp()),
        ):
            with self.assertRaises(RuntimeError):
                verifier.check_https_endpoint("https://api-pruebas.tiendabolsillo.com", check_http_redirect=False)

    @unittest.skipUnless(shutil.which("pwsh") or shutil.which("powershell"), "Requiere PowerShell")
    def test_powershell_local_backend_launcher_validate_only(self):
        shell = shutil.which("pwsh") or shutil.which("powershell")
        res = subprocess.run(
            [
                shell,
                "-NoProfile",
                "-NonInteractive",
                "-ExecutionPolicy",
                "Bypass",
                "-File",
                str(ROOT / "Levantar-Backend-Local.ps1"),
                "-ValidateOnly",
            ],
            capture_output=True,
            text=True,
            encoding="utf-8",
            timeout=20,
        )
        self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
        self.assertIn("validada correctamente", res.stdout)


if __name__ == "__main__":
    unittest.main()
