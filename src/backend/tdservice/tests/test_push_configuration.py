"""Firebase configuration tests; all SDK I/O and credential reads are mocked."""

import importlib.util
import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory
import types
import unittest
from unittest.mock import MagicMock, patch


PUSH_PATH = Path(__file__).parents[1] / "src/tdservice/notification/push.py"
FIREBASE_FIELDS = (
    "type", "project_id", "private_key_id", "private_key", "client_email",
    "client_id", "auth_uri", "token_uri", "auth_provider_x509_cert_url", "client_x509_cert_url",
)


class PushConfigurationTests(unittest.TestCase):
    def load_push(self, env=None, initialized=True):
        firebase = types.ModuleType("firebase_admin")
        firebase._apps = {"test": object()} if initialized else {}
        firebase.credentials = MagicMock()
        firebase.messaging = MagicMock()
        firebase.messaging.UnregisteredError = type("UnregisteredError", (Exception,), {})
        firebase.messaging.SenderIdMismatchError = type("SenderIdMismatchError", (Exception,), {})
        firebase.initialize_app = MagicMock()
        self.firebase = firebase
        self.environment = patch.dict(os.environ, env or {}, clear=True)
        self.environment.start()
        self.addCleanup(self.environment.stop)
        spec = importlib.util.spec_from_file_location("push_configuration_test", PUSH_PATH)
        module = importlib.util.module_from_spec(spec)
        with patch.dict("sys.modules", {"firebase_admin": firebase}), patch(
            "importlib.resources.files", side_effect=FileNotFoundError
        ) as files:
            spec.loader.exec_module(module)
        self.files = files
        return module

    def test_explicit_local_opt_out_needs_no_credentials(self):
        for environment in ("dev", "development", "local", "test"):
            with self.subTest(environment=environment):
                module = self.load_push(
                    {"ENVIRONMENT": environment, "FIREBASE_ENABLED": "false"},
                    initialized=False,
                )
                module.init_firebase()
                self.firebase.credentials.Certificate.assert_not_called()
                self.firebase.initialize_app.assert_not_called()
                self.files.assert_not_called()

    def test_opt_out_rejects_production_unknown_and_missing_environment(self):
        for environment in (None, "production", "staging", "unknown"):
            with self.subTest(environment=environment):
                env = {"FIREBASE_ENABLED": "false"}
                if environment:
                    env["ENVIRONMENT"] = environment
                with self.assertRaisesRegex(RuntimeError, "FIREBASE_ENABLED"):
                    self.load_push(env)

    def test_environment_alias_cannot_override_production(self):
        with self.assertRaisesRegex(RuntimeError, "FIREBASE_ENABLED"):
            self.load_push({"FIREBASE_ENABLED": "false", "ENVIRONMENT": "production", "ENV": "test"})
        self.load_push({"FIREBASE_ENABLED": "false", "ENV": "test"}, initialized=False)
        self.firebase.initialize_app.assert_not_called()

    def test_invalid_flag_rejects_startup(self):
        with self.assertRaisesRegex(RuntimeError, "FIREBASE_ENABLED"):
            self.load_push({"FIREBASE_ENABLED": "typo", "ENVIRONMENT": "test"})

    def test_default_enabled_still_requires_credentials(self):
        with self.assertRaisesRegex(RuntimeError, "credenciales válidas de Firebase"):
            self.load_push(initialized=False)

    def test_explicit_mounted_credentials_are_used_without_filling_partial_environment(self):
        fixture = {name: f"fixture-{name}" for name in FIREBASE_FIELDS}
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "mounted-firebase.json"
            path.write_text(json.dumps(fixture), encoding="utf8")
            self.load_push({"FIREBASE_CREDENTIALS_FILE": str(path), "FIREBASE_PROJECT_ID": "partial"},
                           initialized=False)
            self.firebase.credentials.Certificate.assert_called_once_with(fixture)
            self.files.assert_not_called()

    def test_complete_environment_keeps_priority_over_the_mounted_file(self):
        fixture = {name: f"fixture-{name}" for name in FIREBASE_FIELDS}
        env = {f"FIREBASE_{name.upper()}": value for name, value in fixture.items()}
        with TemporaryDirectory() as tmp:
            env["FIREBASE_CREDENTIALS_FILE"] = str(Path(tmp) / "missing.json")
            self.load_push(env, initialized=False)
            self.firebase.credentials.Certificate.assert_called_once_with(
                {**fixture, "universe_domain": "googleapis.com"}
            )
            self.files.assert_not_called()

    def test_invalid_mounted_credentials_fail_without_using_a_local_resource(self):
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "mounted-firebase.json"
            path.write_text('{"project_id": "fixture"}', encoding="utf8")
            with self.assertRaisesRegex(RuntimeError, "FIREBASE_CREDENTIALS_FILE"):
                self.load_push({"FIREBASE_CREDENTIALS_FILE": str(path)}, initialized=False)
            self.firebase.credentials.Certificate.assert_not_called()
            self.firebase.initialize_app.assert_not_called()

    def test_enabled_initializes_once_and_preserves_send_results(self):
        module = self.load_push()
        with patch.object(module, "_get_firebase_creds", return_value={"project_id": "test"}):
            self.firebase._apps.clear()
            module.init_firebase()
        self.firebase.credentials.Certificate.assert_called_once_with({"project_id": "test"})
        self.firebase.initialize_app.assert_called_once_with(self.firebase.credentials.Certificate.return_value)
        self.firebase._apps["test"] = object()
        self.firebase.messaging.send.return_value = "message-id"
        for send in (module.send_web_push_notification, module.send_mobile_push_notification):
            self.assertEqual(send(fcm_token="test-token", title="T", body="B"), "message-id")
        self.assertEqual(module.send_call_notification(fcm_token="test-token", data={}), "message-id")
        messages = [object(), object()]
        responses = [object(), object()]
        self.firebase.messaging.send_each.return_value.responses = responses
        self.assertIs(module.send_each_push_notifications(messages), responses)
        self.firebase.messaging.send_each.assert_called_once_with(messages)

    def test_disabled_guards_every_send_without_fake_success(self):
        module = self.load_push({"ENVIRONMENT": "test", "FIREBASE_ENABLED": "false"})
        calls = (
            lambda: module.send_web_push_notification(fcm_token="token", title="T", body="B"),
            lambda: module.send_mobile_push_notification(fcm_token="token", title="T", body="B"),
            lambda: module.send_call_notification(fcm_token="token", data={}),
            lambda: module.send_each_push_notifications([object()]),
        )
        for call in calls:
            with self.subTest(call=call), self.assertRaisesRegex(RuntimeError, "Firebase"):
                call()
        self.assertEqual(module.send_each_push_notifications([]), [])
        self.firebase.messaging.send.assert_not_called()
        self.firebase.messaging.send_each.assert_not_called()

    def test_enabled_invalid_tokens_keep_existing_exception_mapping(self):
        module = self.load_push()
        for error in (self.firebase.messaging.UnregisteredError, self.firebase.messaging.SenderIdMismatchError):
            self.firebase.messaging.send.side_effect = error("invalid-token")
            for call in (
                lambda: module.send_web_push_notification(fcm_token="token", title="T", body="B"),
                lambda: module.send_mobile_push_notification(fcm_token="token", title="T", body="B"),
                lambda: module.send_call_notification(fcm_token="token", data={}),
            ):
                with self.subTest(error=error, call=call), self.assertRaises(module.InvalidFcmTokenError):
                    call()
            self.assertTrue(module.is_invalid_token_exception(error()))
        self.assertFalse(module.is_invalid_token_exception(RuntimeError()))


if __name__ == "__main__":
    unittest.main()
