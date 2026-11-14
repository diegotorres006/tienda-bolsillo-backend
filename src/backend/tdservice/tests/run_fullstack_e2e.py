"""Prueba E2E real Frontend (Node/Storefront) -> Backend (Uvicorn/FastAPI) -> PostgreSQL 17."""

from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import socket
import subprocess
import sys
import tempfile
import threading
import time
from urllib.parse import parse_qs, urlparse

import httpx
import psycopg

from tdservice.app.utils.identification import validate as validate_ec_id

BACKEND_TDSERVICE_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = BACKEND_TDSERVICE_DIR.parents[2]
FRONTEND_DIR = Path(os.getenv("E2E_FRONTEND_DIR", REPO_ROOT.parent / "frontend"))

_HEX_CODE_RE = re.compile(r"\b([0-9a-f]{6})\b", re.IGNORECASE)


def _free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def _pick_unused_ec_identity(conn: psycopg.Connection) -> tuple[str, str]:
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


def _cleanup_synthetic_user(
    conn: psycopg.Connection, *, email: str, user_id: int | None, provider_id: int | None
) -> None:
    with conn.cursor() as cur:
        cur.execute(
            "DELETE FROM business_email_verifications WHERE lower(email) = lower(%s)",
            (email,),
        )
        if user_id is None:
            cur.execute("SELECT id FROM usuarios WHERE lower(email) = lower(%s)", (email,))
            row = cur.fetchone()
            user_id = row[0] if row else None
        if provider_id is None and user_id is not None:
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
    if not FRONTEND_DIR.is_dir():
        raise RuntimeError(f"No se encontró el frontend en {FRONTEND_DIR}")

    db_host = os.getenv("DB_HOST", "127.0.0.1")
    db_port = os.getenv("DB_PORT", "5432")
    db_name = os.getenv("DB_NAME", "mi_app_db")
    db_user = os.getenv("DB_USER", "admin")
    db_password = os.getenv("DB_PASSWORD", "PostgresSecure123!")
    pg_dsn = f"postgresql://{db_user}:{db_password}@{db_host}:{db_port}/{db_name}"

    store = _SmtpCaptureStore()
    smtp_server = _make_smtp_server(store)
    smtp_port = smtp_server.server_address[1]
    smtp_thread = threading.Thread(target=smtp_server.serve_forever, daemon=True)
    smtp_thread.start()

    api_port = _free_port()
    api_url = f"http://127.0.0.1:{api_port}"
    temp_dir = tempfile.TemporaryDirectory(prefix="tb-e2e-")
    result_file = Path(temp_dir.name) / "e2e-result.json"

    # Dominio con MX válido (exigido por SignupService.validate_email); SMTP_EMAIL_API_URL apunta al sumidero local.
    created_email = f"e2e.negocio.{int(time.time())}@tiendabolsillo.com"
    created_user_id = None
    created_provider_id = None

    with psycopg.connect(pg_dsn) as conn:
        cedula, ruc = _pick_unused_ec_identity(conn)

    uvicorn_env = {
        **os.environ,
        "SMTP_EMAIL_API_URL": f"http://127.0.0.1:{smtp_port}/send",
        "ENVIRONMENT": "local",
        "FIREBASE_ENABLED": "false",
        "SEED_ADMIN_ENABLED": "false",
        "BACKGROUND_WORKERS_ENABLED": "false",
    }
    uvicorn_proc = subprocess.Popen(
        [
            sys.executable,
            "-m",
            "uvicorn",
            "tdservice:app",
            "--app-dir",
            "src",
            "--host",
            "127.0.0.1",
            "--port",
            str(api_port),
        ],
        cwd=str(BACKEND_TDSERVICE_DIR),
        env=uvicorn_env,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
    )

    try:
        client = httpx.Client(timeout=5.0)
        ready = False
        for _ in range(40):
            if uvicorn_proc.poll() is not None:
                out = uvicorn_proc.stdout.read() if uvicorn_proc.stdout else ""
                raise RuntimeError(f"Uvicorn E2E terminó prematuramente:\n{out}")
            try:
                if client.get(f"{api_url}/docs").status_code == 200:
                    ready = True
                    break
            except Exception:
                pass
            time.sleep(0.25)
        if not ready:
            raise RuntimeError("Uvicorn E2E no respondió en 10 segundos.")

        node_env = {
            **os.environ,
            "NEXT_PUBLIC_API_URL": api_url,
            "E2E_API_URL": api_url,
            "E2E_OTP_URL": f"http://127.0.0.1:{smtp_port}/latest-code",
            "E2E_RESULT_FILE": str(result_file),
            "E2E_CEDULA": cedula,
            "E2E_RUC": ruc,
            "E2E_EMAIL": created_email,
        }
        node_proc = subprocess.run(
            ["node", "--test", "tests/storefront/full-stack-e2e.test.ts"],
            cwd=str(FRONTEND_DIR),
            env=node_env,
            text=True,
        )
        if node_proc.returncode != 0:
            raise RuntimeError(f"Falló el test frontend E2E (exit={node_proc.returncode})")

        if not result_file.is_file():
            raise RuntimeError("No se generó el resultado E2E del frontend.")
        result_data = json.loads(result_file.read_text(encoding="utf-8"))
        created_user_id = int(result_data["userId"])
        created_provider_id = int(result_data["providerId"])

        with store.lock:
            assert len(store.messages) == 1, f"Se esperaba 1 correo capturado, hubo {len(store.messages)}"
            assert store.messages[0]["sender"] == "no-responder@tiendabolsillo.com <no-responder@tiendabolsillo.com>" or "no-responder@tiendabolsillo.com" in store.messages[0]["sender"]

        with psycopg.connect(pg_dsn) as conn, conn.cursor() as cur:
            cur.execute(
                "SELECT count(*) FROM business_email_verifications WHERE lower(email) = lower(%s)",
                (created_email,),
            )
            assert cur.fetchone()[0] == 0, "business_email_verifications debe haberse consumido"

            cur.execute("SELECT email_verified, estado FROM usuarios WHERE id = %s", (created_user_id,))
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

        print(
            f"FULL-STACK E2E OK: user_id={created_user_id} provider_id={created_provider_id} "
            f"ruc={ruc} docs=7 subscription=FREEMIUM(45d) cleanup=done"
        )
        return 0
    finally:
        try:
            with psycopg.connect(pg_dsn) as conn:
                _cleanup_synthetic_user(
                    conn,
                    email=created_email,
                    user_id=created_user_id,
                    provider_id=created_provider_id,
                )
        except Exception as cleanup_exc:
            print(f"WARN cleanup: {cleanup_exc}", file=sys.stderr)
        uvicorn_proc.terminate()
        try:
            uvicorn_proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            uvicorn_proc.kill()
        smtp_server.shutdown()
        smtp_server.server_close()
        temp_dir.cleanup()


if __name__ == "__main__":
    raise SystemExit(main())
