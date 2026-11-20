import asyncio
import logging
import os
import re
import time
from contextlib import asynccontextmanager, suppress

# Ecuador (America/Guayaquil, UTC-5 fijo, sin horario de verano) es la hora
# de referencia de todo el sistema -- fechas de negocio (vencimiento de
# suscripcion, expiracion de solicitudes, etc.) se calculan y muestran en
# hora local del usuario, no UTC. Sin esto, datetime.now() (usado en
# defaults de modelos y en la mayoria de la logica de negocio) toma la
# zona horaria del SO del contenedor -- si el contenedor corre en UTC
# (el default de la imagen de Postgres, y probablemente del hosting),
# quedaba desalineado hasta 5 horas contra lo que Ecuador considera "hoy".
# Debe fijarse ANTES de cualquier datetime.now() en el proceso, por eso
# vive al inicio de este modulo (el entrypoint de la app).
os.environ["TZ"] = "America/Guayaquil"
if hasattr(time, "tzset"):
    time.tzset()

from fastapi import FastAPI, HTTPException
from fastapi import Response as FastAPIResponse
from fastapi.responses import HTMLResponse
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel

from tdservice.app.api.router import router_v1
from tdservice.app.core.events import register_event_handlers
from tdservice.app.core.exception_handlers import (
    app_exception_handler,
    register_global_exception_handlers,
)
from tdservice.app.core.exceptions import BaseAppException
from tdservice.app.jobs import (
    ampliacion_radio_worker,
    cleanup_notifications_worker,
    cleanup_request_images_worker,
    delivery_reminders_worker,
    escalamiento_traspaso_worker,
    expired_accepted_chats_worker,
    expired_requests_worker,
    expired_reservations_worker,
    orphaned_calls_sweep_worker,
)

from tdservice.app.jobs.subscription_reminders_job import subscription_reminders_worker
from tdservice.app.services.chas_checkout import chas_reconciliation_worker
from tdservice.app.api.v1.pagos import deuna_reconciliation_worker

_tdservice_logger = logging.getLogger("tdservice")
if not _tdservice_logger.handlers:
    _h = logging.StreamHandler()
    _h.setFormatter(logging.Formatter("%(levelname)-8s %(name)s — %(message)s"))
    _tdservice_logger.addHandler(_h)
_tdservice_logger.setLevel(logging.INFO)


def _env_bool(name: str, default: bool) -> bool:
    raw = os.getenv(name)
    if raw is None:
        return default
    return raw.strip().lower() in {"1", "true", "yes", "on"}


def _startup_enabled(name: str, *, default: bool = True) -> bool:
    raw = os.getenv(name, str(default)).strip().lower()
    if raw not in {"1", "true", "yes", "on", "0", "false", "no", "off"}:
        raise RuntimeError(f"{name} debe ser un booleano válido")
    enabled = _env_bool(name, default)
    environment = (os.getenv("ENVIRONMENT") or os.getenv("ENV") or "").strip().lower()
    if enabled != default and environment not in {"dev", "development", "local", "test"}:
        raise RuntimeError(f"{name}={str(enabled).lower()} solo se permite en desarrollo o pruebas locales")
    return enabled


def _cors_origins() -> list[str]:
    raw = os.getenv("CORS_ALLOWED_ORIGINS", "")
    if raw.strip():
        return [origin.strip() for origin in raw.split(",") if origin.strip()]

    return [
        "http://localhost:3000",
        "http://127.0.0.1:3000",
        "http://localhost:8082",
        "http://127.0.0.1:8082",
        "https://tiendabolsillo.com",
        "https://www.tiendabolsillo.com",
    ]

"""
To test run:

curl -X POST http://186.4.240.226:8083/test \
    -H "Content-Type: application/json" \
    --data '{"query": "ping"}'
"""

@asynccontextmanager
async def lifespan(app: FastAPI):
    seed_enabled = _startup_enabled("SEED_ADMIN_ENABLED", default=False)
    workers_enabled = _startup_enabled("BACKGROUND_WORKERS_ENABLED")
    if seed_enabled:
        seed_email = os.getenv("SEED_ADMIN_EMAIL", "").strip().lower()
        seed_password = os.getenv("SEED_ADMIN_PASSWORD", "")
        if not seed_email:
            raise RuntimeError("SEED_ADMIN_EMAIL es obligatorio para crear el administrador local")
        if not seed_password.strip():
            raise RuntimeError("SEED_ADMIN_PASSWORD es obligatorio para crear el administrador local")

    from tdservice.app.services import chat_service as _cs
    _cs._main_loop = asyncio.get_running_loop()

    register_event_handlers()

    if seed_enabled:
        from tdservice.app.services.admin_seeder import seed_admin
        await asyncio.get_running_loop().run_in_executor(None, seed_admin, seed_email, seed_password)

    all_tasks = []
    if workers_enabled:
        workers = (
            expired_requests_worker,
            expired_reservations_worker,
            delivery_reminders_worker,
            subscription_reminders_worker,
            chas_reconciliation_worker,
            deuna_reconciliation_worker,
            expired_accepted_chats_worker,
            cleanup_notifications_worker,
            cleanup_request_images_worker,
            orphaned_calls_sweep_worker,
            ampliacion_radio_worker,
            escalamiento_traspaso_worker,
        )
        all_tasks = [asyncio.create_task(worker()) for worker in workers]
    if _env_bool("BUSINESS_EMAIL_WORKER_ENABLED", workers_enabled):
        from tdservice.app.services.business_email_outbox import business_email_worker
        all_tasks.append(asyncio.create_task(business_email_worker()))
    try:
        yield
    finally:
        for task in all_tasks:
            task.cancel()
        for task in all_tasks:
            with suppress(asyncio.CancelledError):
                await task


app = FastAPI(
    title="Tienda Bolsillo Service",
    description="API para el servicio de Tienda Bolsillo",
    version="1.0.0",
    lifespan=lifespan,
)

cors_origins = _cors_origins()
cors_allow_credentials = _env_bool("CORS_ALLOW_CREDENTIALS", True)
if "*" in cors_origins:
    cors_allow_credentials = False

app.add_middleware(
    CORSMiddleware,
    allow_origins=cors_origins,
    allow_credentials=cors_allow_credentials,
    allow_methods=["*"],
    allow_headers=["*"],
)

register_global_exception_handlers(app)

app.add_exception_handler(BaseAppException, app_exception_handler) # type: ignore

app.include_router(router_v1)


class Request(BaseModel):
    query: str


class Response(BaseModel):
    result: str


@app.post("/test", response_model=Response)
async def test(payload: Request):
    if payload.query == "ping":
        return Response(result="pong")

    raise HTTPException(status_code=400, detail="Invalid value.")


@app.options("/{full_path:path}")
async def options_catch_all(full_path: str):
    return FastAPIResponse(status_code=200)


_VERIFY_CODE_PATTERN = re.compile(r"^[0-9a-f]{1,12}$")

_VERIFY_PAGE_TEMPLATE = """
<!DOCTYPE html>
<html lang="es">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Verificar cuenta — Tienda Bolsillo</title>
    {refresh_meta}
</head>
<body style="font-family: Arial, sans-serif; color: #333; text-align: center; padding: 32px 20px; background: #fafafa;">
    <div style="max-width: 420px; margin: 0 auto;">
        <h2 style="margin-bottom: 24px;">Tienda Bolsillo</h2>
        {status_block}
        {code_block}
    </div>
</body>
</html>
"""

_VERIFY_STATUS_VALID = """
<p>Estamos abriendo la app...</p>
<p style="font-size: 13px; color: #777;">Si no pasa nada en unos segundos, tocá el botón:</p>
<a href="{deep_link}"
   style="display:inline-block;background-color:#DC2626;color:#ffffff;
          text-decoration:none;padding:12px 28px;border-radius:6px;
          font-weight:bold;margin:16px 0;">
    Abrir la app Tienda Bolsillo
</a>
"""

_VERIFY_STATUS_INVALID = """
<p>Este link no es válido o ya expiró.</p>
<p style="font-size: 13px; color: #777;">Volvé a la app y pedí que te reenvíen el código de verificación.</p>
"""

_VERIFY_CODE_BLOCK = """
<p style="font-size: 13px; color: #777; margin-top: 24px;">
    ¿Seguís sin poder abrir la app? Ingresá este código manualmente:
</p>
<div style="background-color: #f8f9fa; padding: 12px; margin: 12px 0; border: 2px solid #DC2626; border-radius: 5px;">
    <p style="margin: 0; font-size: 24px; font-family: monospace; letter-spacing: 3px; font-weight: bold;">{code}</p>
</div>
"""


@app.get("/verify", response_class=HTMLResponse)
async def verify_deep_link_landing(code: str = "") -> str:
    """Página puente para el botón "Abrir la app y autocompletar" del email
    de verificación. Gmail y otros clientes de correo no respetan links con
    esquema personalizado (tiendabolsillo://) dentro del cuerpo del mensaje
    -- por eso el botón apunta acá (https://), y esta página es la que
    intenta abrir el esquema personalizado, algo que sí funciona desde un
    navegador real."""
    code_valido = code if _VERIFY_CODE_PATTERN.fullmatch(code) else ""

    if code_valido:
        deep_link = f"tiendabolsillo://verify?code={code_valido}"
        refresh_meta = f'<meta http-equiv="refresh" content="0;url={deep_link}">'
        status_block = _VERIFY_STATUS_VALID.format(deep_link=deep_link)
        code_block = _VERIFY_CODE_BLOCK.format(code=code_valido)
    else:
        refresh_meta = ""
        status_block = _VERIFY_STATUS_INVALID
        code_block = ""

    return _VERIFY_PAGE_TEMPLATE.format(
        refresh_meta=refresh_meta,
        status_block=status_block,
        code_block=code_block,
    )
