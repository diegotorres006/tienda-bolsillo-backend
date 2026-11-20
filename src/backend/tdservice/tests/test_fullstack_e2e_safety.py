import os
from pathlib import Path
import socket
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock, patch

import run_fullstack_e2e as runner


FIXTURE_ENV = {
    "DB_HOST": "127.0.0.1",
    "DB_PORT": "15432",
    "DB_NAME": "tb_e2e_case",
    "DB_USER": "fixture-user",
    "DB_PASSWORD": "fixture-password",
    "E2E_DB_TOKEN": "a" * 32,
}


class FullstackE2ESafetyTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        front = Path(temp.name)
        test_file = front / "tests/storefront/full-stack-e2e.test.ts"
        test_file.parent.mkdir(parents=True)
        test_file.touch()
        for mock_patch in (
            patch.object(runner, "FRONTEND_DIR", front),
            patch.object(runner.psycopg, "connect"),
            patch.object(runner, "_make_smtp_server", side_effect=AssertionError("mail before DB guard")),
            patch.object(runner.subprocess, "Popen", side_effect=AssertionError("API before DB guard")),
        ):
            mock_patch.start()
            self.addCleanup(mock_patch.stop)

    def test_missing_and_nonlocal_settings_fail_before_opening_connections(self):
        cases = [
            ({}, "DB_HOST"),
            ({**FIXTURE_ENV, "DB_HOST": "fixture.invalid"}, "DB_HOST"),
            ({**FIXTURE_ENV, "DB_NAME": "mi_app_db"}, "DB_NAME"),
            ({**FIXTURE_ENV, "DB_PORT": "0"}, "DB_PORT"),
            ({**FIXTURE_ENV, "DB_PASSWORD": ""}, "DB_PASSWORD"),
            ({**FIXTURE_ENV, "E2E_DB_TOKEN": ""}, "E2E_DB_TOKEN"),
        ]
        for env, field in cases:
            with self.subTest(field=field), patch.dict(os.environ, env, clear=True):
                with self.assertRaisesRegex(RuntimeError, field):
                    runner.main()
        runner.psycopg.connect.assert_not_called()
        runner._make_smtp_server.assert_not_called()
        runner.subprocess.Popen.assert_not_called()

    def test_loopback_without_exact_fixture_marker_does_not_start_services(self):
        conn = runner.psycopg.connect.return_value.__enter__.return_value
        cursor = conn.cursor.return_value.__enter__.return_value
        cursor.fetchone.return_value = ("tb-e2e:" + "b" * 32,)
        env = {**FIXTURE_ENV, "PGHOSTADDR": "192.0.2.10"}
        with patch.dict(os.environ, env, clear=True), self.assertRaisesRegex(RuntimeError, "marcador"):
            runner.main()
        self.assertEqual(runner.psycopg.connect.call_args.kwargs.get("hostaddr"), "127.0.0.1")
        self.assertIn("current_database()", cursor.execute.call_args.args[0])
        runner._make_smtp_server.assert_not_called()
        runner.subprocess.Popen.assert_not_called()

    def test_cleanup_derives_ids_from_the_synthetic_email(self):
        conn = Mock()
        cursor = Mock()
        conn.cursor.return_value.__enter__ = Mock(return_value=cursor)
        conn.cursor.return_value.__exit__ = Mock(return_value=False)
        cursor.fetchone.side_effect = [None]
        runner._cleanup_synthetic_user(conn, email="fixture@example.com")
        deletes = [call.args for call in cursor.execute.call_args_list if call.args[0].lstrip().startswith("DELETE")]
        self.assertEqual(len(deletes), 2)
        self.assertTrue(all(args[1] == ("fixture@example.com",) for args in deletes))
        conn.commit.assert_called_once()

    def test_child_advertises_the_loopback_socket_it_passes_to_uvicorn(self):
        conn = runner.psycopg.connect.return_value.__enter__.return_value
        conn.cursor.return_value.__enter__.return_value.fetchone.return_value = ("tb-e2e:" + "a" * 32,)
        port_file = runner.FRONTEND_DIR / "api-port"
        uvicorn = Mock()

        def check_socket(*, sockets):
            self.assertEqual(len(sockets), 1)
            host, port = sockets[0].getsockname()
            self.assertEqual(host, "127.0.0.1")
            self.assertEqual(port_file.read_text(encoding="ascii"), str(port))

        uvicorn.Server.return_value.run.side_effect = check_socket
        with (
            patch.dict(os.environ, FIXTURE_ENV, clear=True),
            patch.dict(sys.modules, {"uvicorn": uvicorn}),
            patch.object(sys, "path", sys.path.copy()),
            patch.object(socket.socket, "connect", socket.socket.connect),
            patch.object(socket.socket, "connect_ex", socket.socket.connect_ex),
            patch.object(socket, "getaddrinfo", socket.getaddrinfo),
        ):
            runner._serve_fixture(port_file)
        uvicorn.Server.return_value.run.assert_called_once()
        uvicorn.run.assert_not_called()

    def test_readiness_only_queries_the_port_advertised_by_the_child(self):
        process = Mock()
        process.poll.return_value = None
        port_file = runner.FRONTEND_DIR / "api-port"
        with patch.object(runner.httpx, "Client") as client_type, patch.object(runner.time, "sleep"):
            get = client_type.return_value.__enter__.return_value.get
            with self.assertRaisesRegex(RuntimeError, "no respondió"):
                runner._await_fixture_api(process, port_file)
            port_file.write_text("0", encoding="ascii")
            with self.assertRaisesRegex(RuntimeError, "puerto"):
                runner._await_fixture_api(process, port_file)
            get.assert_not_called()

            port_file.write_text("19191", encoding="ascii")
            get.return_value.status_code = 200
            self.assertEqual(runner._await_fixture_api(process, port_file), "http://127.0.0.1:19191")
            get.assert_called_once_with("http://127.0.0.1:19191/api/health")
            process.poll.side_effect = [None, 1, 1]
            process.stdout.read.return_value = "detenido"
            with self.assertRaisesRegex(RuntimeError, "prematuramente"):
                runner._await_fixture_api(process, port_file)


if __name__ == "__main__":
    unittest.main()
