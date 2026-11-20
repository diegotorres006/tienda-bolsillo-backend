import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from tdservice.app.core.config import _load_config
from tdservice.app.core.email_config import load_email_config


class RuntimeConfigurationFilesTests(unittest.TestCase):
    def test_mounted_config_is_shared_with_email_but_fields_keep_environment_priority(self):
        file_data = {
            "postgres": {"name": "mounted-db", "user": "mounted-user"},
            "smtp_server": "mounted-smtp.invalid",
            "smtp_username": "mounted-mail-user",
        }
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "mounted-config.json"
            path.write_text(json.dumps(file_data), encoding="utf8")
            env = {"TDSERVICE_CONFIG_FILE": str(path), "DB_NAME": "environment-db",
                   "SMTP_SERVER": "environment-smtp.invalid"}
            with patch.dict(os.environ, env, clear=True):
                app = _load_config("config.json")
                mail = load_email_config()
            self.assertEqual((app.postgres.name, app.postgres.user), ("environment-db", "mounted-user"))
            self.assertEqual((mail.smtp_server, mail.smtp_username),
                             ("environment-smtp.invalid", "mounted-mail-user"))

    def test_invalid_explicit_config_fails_closed_for_both_loaders(self):
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "mounted-config.json"
            for content in (None, '["not an object"]', '{"invalid":'):
                if content is not None:
                    path.write_text(content, encoding="utf8")
                with patch.dict(os.environ, {"TDSERVICE_CONFIG_FILE": str(path)}, clear=True):
                    for load in (_load_config, load_email_config):
                        with self.subTest(load=load.__name__, content=content), \
                                self.assertRaisesRegex(RuntimeError, "TDSERVICE_CONFIG_FILE"):
                            load("config.json")

    def test_config_in_source_is_still_an_optional_fallback(self):
        with TemporaryDirectory() as tmp:
            source = Path(tmp)
            (source / "config.json").write_text(
                '{"postgres":{"name":"fixture-db"},"smtp_username":"fixture-mail"}', encoding="utf8"
            )
            with patch.dict(os.environ, {}, clear=True), patch("importlib.resources.files", return_value=source):
                self.assertEqual(_load_config("config.json").postgres.name, "fixture-db")
                self.assertEqual(load_email_config().smtp_username, "fixture-mail")


if __name__ == "__main__":
    unittest.main()
