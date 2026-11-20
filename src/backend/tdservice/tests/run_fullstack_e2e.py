"""Prueba E2E real Frontend (Node/Storefront) -> Backend (Uvicorn/FastAPI) -> PostgreSQL 17."""

from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import base64
import json
import os
from pathlib import Path
import re
import runpy
import secrets
import socket
import subprocess
import sys
import tempfile
import threading
import time
from urllib.parse import parse_qs, urlparse

import httpx
import psycopg

BACKEND_TDSERVICE_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = BACKEND_TDSERVICE_DIR.parents[2]
FRONTEND_DIR = Path(os.getenv("E2E_FRONTEND_DIR", REPO_ROOT.parent / "tiendabolsillo-frontend"))

_HEX_CODE_RE = re.compile(r"\b([0-9a-f]{6})\b", re.IGNORECASE)
_FIXTURE_SENDER = "qa-e2e@example.com"


def _fixture_database() -> tuple[dict, str]:
    if os.getenv("DB_HOST") != "127.0.0.1":
        raise RuntimeError("DB_HOST debe ser 127.0.0.1 para el E2E.")
    port = os.getenv("DB_PORT", "")
    if not re.fullmatch(r"[0-9]{1,5}", port) or not 1 <= int(port) <= 65535:
        raise RuntimeError("DB_PORT debe indicar explícitamente el puerto de pruebas.")
    name = os.getenv("DB_NAME", "")
    if not re.fullmatch(r"tb_e2e_[a-z0-9_]{1,48}", name):
        raise RuntimeError("DB_NAME debe identificar una base descartable tb_e2e_*.")
    user, password = os.getenv("DB_USER"), os.getenv("DB_PASSWORD")
    if not user:
        raise RuntimeError("DB_USER es obligatorio para el E2E.")
    if not password:
        raise RuntimeError("DB_PASSWORD es obligatorio para el E2E.")
    token = os.getenv("E2E_DB_TOKEN", "")
    if not re.fullmatch(r"[0-9a-f]{32}", token):
        raise RuntimeError("E2E_DB_TOKEN debe identificar la base descartable con 32 caracteres hexadecimales.")
    return dict(
        host="127.0.0.1", hostaddr="127.0.0.1", port=int(port), dbname=name,
        user=user, password=password, connect_timeout=5, sslmode="disable", gssencmode="disable",
    ), token


def _require_fixture_marker(conn: psycopg.Connection, token: str) -> None:
    with conn.cursor() as cur:
        cur.execute("""
            SELECT pg_catalog.shobj_description(oid, 'pg_database')
            FROM pg_catalog.pg_database WHERE datname = current_database()
        """)
        marker = cur.fetchone()
    if marker != (f"tb-e2e:{token}",):
        raise RuntimeError("La base no tiene el marcador descartable esperado.")


def _system_env() -> dict[str, str]:
    allowed = {
        "path", "pathext", "systemroot", "windir", "comspec", "temp", "tmp", "tmpdir", "systemdrive",
        "programfiles", "programfiles(x86)", "number_of_processors", "processor_architecture",
    }
    return {key: value for key, value in os.environ.items() if key.lower() in allowed}


def _serve_fixture(port_file: Path) -> None:
    connect, connect_ex = socket.socket.connect, socket.socket.connect_ex
    getaddrinfo = socket.getaddrinfo

    def local_address(address):
        if not isinstance(address, tuple) or address[0] not in ("127.0.0.1", "::1"):
            raise RuntimeError("El E2E no permite conexiones externas.")

    def checked_connect(sock, address):
        local_address(address)
        return connect(sock, address)

    def checked_connect_ex(sock, address):
        local_address(address)
        return connect_ex(sock, address)

    def checked_lookup(host, *args, **kwargs):
        if host not in ("127.0.0.1", "::1", "localhost", None):
            raise RuntimeError("El E2E no permite DNS externo.")
        return getaddrinfo(host, *args, **kwargs)

    socket.socket.connect = checked_connect
    socket.socket.connect_ex = checked_connect_ex
    socket.getaddrinfo = checked_lookup
    settings, token = _fixture_database()
    with psycopg.connect(**settings) as conn:
        _require_fixture_marker(conn, token)
    import uvicorn

    sys.path.insert(0, str(BACKEND_TDSERVICE_DIR / "src"))
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        if hasattr(socket, "SO_EXCLUSIVEADDRUSE"):
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
        pending_port = port_file.with_suffix(".tmp")
        pending_port.write_text(str(port), encoding="ascii")
        pending_port.replace(port_file)
        config = uvicorn.Config("tdservice:app", host="127.0.0.1", port=port, log_level="warning", workers=1)
        uvicorn.Server(config).run(sockets=[sock])


def _await_fixture_api(process: subprocess.Popen, port_file: Path) -> str:
    api_url = None
    with httpx.Client(timeout=2.0, trust_env=False) as client:
        for _ in range(40):
            if process.poll() is not None:
                out = process.stdout.read() if process.stdout else ""
                raise RuntimeError(f"Uvicorn E2E terminó prematuramente:\n{out}")
            if api_url is None and port_file.is_file():
                port = port_file.read_text(encoding="ascii")
                if not re.fullmatch(r"[0-9]{1,5}", port) or not 1 <= int(port) <= 65535:
                    raise RuntimeError("El hijo E2E no publicó un puerto válido.")
                api_url = f"http://127.0.0.1:{int(port)}"
            if api_url is not None:
                try:
                    if client.get(f"{api_url}/api/health").status_code == 200 and process.poll() is None:
                        return api_url
                except httpx.HTTPError:
                    pass
            time.sleep(0.25)
    raise RuntimeError("Uvicorn E2E no respondió durante el sondeo de arranque.")


def _pick_unused_ec_identity(conn: psycopg.Connection) -> tuple[str, str]:
    validation_file = BACKEND_TDSERVICE_DIR / "src/tdservice/app/utils/identification.py"
    validate_ec_id = runpy.run_path(str(validation_file))["validate"]
    with conn.cursor() as cur:
        for seq in range(500, 999):
            prefix = f"01029{seq:04d}"
            candidate = next(
                (f"{prefix}{d}" for d in range(10) if validate_ec_id(f"{prefix}{d}")),
                None,
            )
            if not candidate:
                continue
            ruc = candidate + "001"
            cur.execute(
                "SELECT 1 FROM proveedores WHERE ruc = %s OR cedula = %s LIMIT 1",
                (ruc, candidate),
            )
            if cur.fetchone() is None and validate_ec_id(ruc):
                return candidate, ruc
    raise RuntimeError("No se encontró una cédula/RUC de prueba libre.")


def _cleanup_synthetic_user(conn: psycopg.Connection, *, email: str) -> None:
    with conn.cursor() as cur:
        cur.execute(
            "DELETE FROM business_email_verifications WHERE lower(email) = lower(%s)",
            (email,),
        )
        cur.execute(
            "DELETE FROM business_email_verification_history WHERE lower(email) = lower(%s)",
            (email,),
        )
        cur.execute("SELECT id FROM usuarios WHERE lower(email) = lower(%s)", (email,))
        row = cur.fetchone()
        user_id = row[0] if row else None
        provider_id = None
        if user_id is not None:
            cur.execute("SELECT id FROM proveedores WHERE usuario_id = %s", (user_id,))
            row = cur.fetchone()
            provider_id = row[0] if row else None

        if provider_id is not None:
            cur.execute(
                "DELETE FROM documentos WHERE proveedor_id = %s",
                (provider_id,),
            )
            cur.execute(
                "DELETE FROM solicitudes_actualizacion_identidad WHERE proveedor_id = %s",
                (provider_id,),
            )
            cur.execute(
                "DELETE FROM suscripciones WHERE proveedor_id = %s",
                (provider_id,),
            )
            cur.execute(
                "DELETE FROM telefonos WHERE proveedor_id = %s OR local_proveedor_id IN (SELECT id FROM locales_proveedor WHERE proveedor_id = %s)",
                (provider_id, provider_id),
            )
            cur.execute(
                "DELETE FROM direcciones WHERE proveedor_id = %s OR local_proveedor_id IN (SELECT id FROM locales_proveedor WHERE proveedor_id = %s)",
                (provider_id, provider_id),
            )
            cur.execute(
                "DELETE FROM proveedor_categoria WHERE proveedor_id = %s",
                (provider_id,),
            )
            cur.execute(
                "DELETE FROM locales_proveedor WHERE proveedor_id = %s",
                (provider_id,),
            )
            cur.execute("DELETE FROM proveedores WHERE id = %s", (provider_id,))

        if user_id is not None:
            cur.execute("DELETE FROM cuentas WHERE usuario_id = %s", (user_id,))
            cur.execute("DELETE FROM refresh_tokens WHERE usuario_id = %s", (user_id,))
            cur.execute("DELETE FROM usuarios_roles WHERE usuario_id = %s", (user_id,))
            cur.execute("DELETE FROM notificaciones WHERE usuario_id = %s", (user_id,))
            cur.execute("DELETE FROM usuarios WHERE id = %s", (user_id,))
    conn.commit()


class _SmtpCaptureStore:
    def __init__(self) -> None:
        self.lock = threading.Lock()
        self.codes_by_email: dict[str, str] = {}
        self.messages: list[dict] = []


def _make_smtp_server(store: _SmtpCaptureStore) -> ThreadingHTTPServer:
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, fmt, *args):
            return

        def do_POST(self):
            length = int(self.headers.get("Content-Length", "0"))
            raw = self.rfile.read(length).decode("utf-8")
            payload = json.loads(raw)
            body_text = (payload.get("text_body") or "") + "\n" + (payload.get("html_body") or "")
            # Priorizar el bloque del código destacado si existe; respaldo con 6 hex.
            styled = re.search(r"font-size:\s*28px[^>]*>\s*([0-9a-f]{6})\s*<", payload.get("html_body") or "", re.I)
            match = styled or _HEX_CODE_RE.search(body_text)
            code = match.group(1).lower() if match else ""
            with store.lock:
                store.messages.append(payload)
                for recipient in payload.get("to", []):
                    store.codes_by_email[recipient.strip().lower()] = code
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(b'{"data": {"succeeded": 1, "failed": 0}}')

        def do_GET(self):
            parsed = urlparse(self.path)
            if parsed.path != "/latest-code":
                self.send_response(404)
                self.end_headers()
                return
            email = (parse_qs(parsed.query).get("email") or [""])[0].strip().lower()
            with store.lock:
                code = store.codes_by_email.get(email)
            if not code:
                self.send_response(404)
                self.end_headers()
                return
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(json.dumps({"code": code}).encode("utf-8"))

    return ThreadingHTTPServer(("127.0.0.1", 0), Handler)


def main() -> int:
    if not (FRONTEND_DIR / "tests/storefront/full-stack-e2e.test.ts").is_file():
        raise RuntimeError(f"No se encontró el frontend en {FRONTEND_DIR}")

    database, fixture_token = _fixture_database()
    with psycopg.connect(**database) as conn:
        _require_fixture_marker(conn, fixture_token)
        cedula, ruc = _pick_unused_ec_identity(conn)

    store = _SmtpCaptureStore()
    smtp_server = _make_smtp_server(store)
    smtp_port = smtp_server.server_address[1]
    smtp_thread = threading.Thread(target=smtp_server.serve_forever, daemon=True)

    temp_dir = tempfile.TemporaryDirectory(prefix="tb-e2e-")
    result_file = Path(temp_dir.name) / "e2e-result.json"
    created_email = f"e2e-{secrets.token_hex(10)}@example.com"
    uvicorn_proc = None
    try:
        smtp_thread.start()
        port_file = Path(temp_dir.name) / "api-port"
        qa_config = Path(temp_dir.name) / "qa-config.json"
        qa_config.write_text("{}", encoding="utf-8")
        uvicorn_env = {
            **_system_env(),
            "DB_HOST": database["host"],
            "DB_PORT": str(database["port"]),
            "DB_NAME": database["dbname"],
            "DB_USER": database["user"],
            "DB_PASSWORD": database["password"],
            "E2E_DB_TOKEN": fixture_token,
            "TDSERVICE_CONFIG_FILE": str(qa_config),
            "UPLOADS_BASE_DIR": str(Path(temp_dir.name) / "uploads"),
            "JWT_SECRET_KEY": secrets.token_hex(32),
            "ACCOUNTS_ENCRYPTION_KEY": base64.b64encode(secrets.token_bytes(32)).decode(),
            "ACCOUNTS_HMAC_KEY": base64.b64encode(secrets.token_bytes(32)).decode(),
            "EMAIL_PROVIDER": "smtp2go",
            "SMTP_EMAIL_FROM": _FIXTURE_SENDER,
            "SMTP_EMAIL_FROM_NAME": "QA local",
            "SMTP_EMAIL_API_KEY": "api-" + secrets.token_hex(16),
            "SMTP_EMAIL_API_URL": f"http://127.0.0.1:{smtp_port}/send",
            "EMAIL_CHECK_DELIVERABILITY": "false",
            "ENVIRONMENT": "test",
            "FIREBASE_ENABLED": "false",
            "SEED_ADMIN_ENABLED": "false",
            "BACKGROUND_WORKERS_ENABLED": "false",
            "BUSINESS_EMAIL_WORKER_ENABLED": "false",
            "CHAS_CHECKOUT_ENABLED": "0",
        }
        bootstrap = (
            "import sys; from pathlib import Path; sys.path.insert(0, sys.argv[1]); "
            "from run_fullstack_e2e import _serve_fixture; _serve_fixture(Path(sys.argv[2]))"
        )
        uvicorn_proc = subprocess.Popen(
            [sys.executable, "-I", "-B", "-u", "-c", bootstrap, str(Path(__file__).resolve().parent), str(port_file)],
            cwd=temp_dir.name,
            env=uvicorn_env,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            encoding="utf-8",
        )
        api_url = _await_fixture_api(uvicorn_proc, port_file)

        node_env = {
            **_system_env(),
            "NEXT_PUBLIC_API_URL": api_url,
            "E2E_API_URL": api_url,
            "E2E_OTP_URL": f"http://127.0.0.1:{smtp_port}/latest-code",
            "E2E_RESULT_FILE": str(result_file),
            "E2E_CEDULA": cedula,
            "E2E_RUC": ruc,
            "E2E_EMAIL": created_email,
        }
        node_proc = subprocess.run(
            ["node", "--test", "--test-force-exit", "--test-isolation=none", "tests/storefront/full-stack-e2e.test.ts"],
            cwd=str(FRONTEND_DIR),
            env=node_env,
            text=True,
            timeout=90,
        )
        if node_proc.returncode != 0:
            raise RuntimeError(f"Falló el test frontend E2E (exit={node_proc.returncode})")

        if not result_file.is_file():
            raise RuntimeError("No se generó el resultado E2E del frontend.")
        result_data = json.loads(result_file.read_text(encoding="utf-8"))
        assert result_data["email"] == created_email, "El resultado no corresponde al correo sintético."
        created_user_id = int(result_data["userId"])
        created_provider_id = int(result_data["providerId"])

        with store.lock:
            assert len(store.messages) == 1, f"Se esperaba 1 correo capturado, hubo {len(store.messages)}"
            assert _FIXTURE_SENDER in store.messages[0]["sender"]

        with psycopg.connect(**database) as conn, conn.cursor() as cur:
            _require_fixture_marker(conn, fixture_token)
            cur.execute(
                "SELECT count(*) FROM business_email_verifications WHERE lower(email) = lower(%s)",
                (created_email,),
            )
            assert cur.fetchone()[0] == 0, "business_email_verifications debe haberse consumido"

            cur.execute(
                "SELECT email_verified, estado FROM usuarios WHERE id = %s AND lower(email) = lower(%s)",
                (created_user_id, created_email),
            )
            user_row = cur.fetchone()
            assert user_row is not None and user_row[0] is True, f"Usuario inválido: {user_row}"

            cur.execute(
                "SELECT count(*) FROM usuarios_roles WHERE usuario_id = %s AND rol = 'PROVEEDOR' AND activo = true",
                (created_user_id,),
            )
            assert cur.fetchone()[0] == 1, "Debe tener rol PROVEEDOR activo"

            cur.execute("SELECT ruc, estado FROM proveedores WHERE id = %s", (created_provider_id,))
            prov_row = cur.fetchone()
            assert prov_row == (ruc, "PENDIENTE"), f"Proveedor inesperado: {prov_row}"

            checks = [
                ("proveedor_categoria", "proveedor_id", created_provider_id, 1),
                ("locales_proveedor", "proveedor_id", created_provider_id, 1),
                ("cuentas", "usuario_id", created_user_id, 1),
                ("documentos", "proveedor_id", created_provider_id, 7),
                ("solicitudes_actualizacion_identidad", "proveedor_id", created_provider_id, 1),
                ("suscripciones", "proveedor_id", created_provider_id, 1),
            ]
            for table, col, val, expected_min in checks:
                cur.execute(f"SELECT count(*) FROM {table} WHERE {col} = %s", (val,))
                actual = cur.fetchone()[0]
                assert actual >= expected_min, f"Tabla {table} esperaba >= {expected_min}, tuvo {actual}"

            cur.execute(
                "SELECT count(*) FROM telefonos WHERE (proveedor_id = %s OR local_proveedor_id IN (SELECT id FROM locales_proveedor WHERE proveedor_id = %s)) AND numero = '0991234567'",
                (created_provider_id, created_provider_id),
            )
            assert cur.fetchone()[0] >= 1, "Falta el teléfono del local en PostgreSQL"

            cur.execute(
                "SELECT count(*) FROM direcciones WHERE proveedor_id = %s OR local_proveedor_id IN (SELECT id FROM locales_proveedor WHERE proveedor_id = %s)",
                (created_provider_id, created_provider_id),
            )
            assert cur.fetchone()[0] >= 1, "Falta la dirección del local en PostgreSQL"

            cur.execute(
                "SELECT s.local_id, p.tipo, p.dias_prueba_gratis FROM suscripciones s JOIN planes p ON p.id = s.plan_id WHERE s.proveedor_id = %s",
                (created_provider_id,),
            )
            sub_row = cur.fetchone()
            assert sub_row is not None and sub_row[0] is not None and sub_row[1] == "FREEMIUM" and sub_row[2] == 45, (
                f"Suscripción bono 45 días inválida: {sub_row}"
            )

    finally:
        if uvicorn_proc is not None:
            uvicorn_proc.terminate()
            try:
                uvicorn_proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                uvicorn_proc.kill()
                uvicorn_proc.wait()
            if uvicorn_proc.stdout:
                uvicorn_proc.stdout.close()
        if smtp_thread.is_alive():
            smtp_server.shutdown()
            smtp_thread.join(timeout=5)
        smtp_server.server_close()
        temp_dir.cleanup()
        with psycopg.connect(**database) as conn:
            _require_fixture_marker(conn, fixture_token)
            _cleanup_synthetic_user(conn, email=created_email)
    print("FULL-STACK E2E OK: 7 documentos, FREEMIUM 45 días y limpieza confirmada.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
