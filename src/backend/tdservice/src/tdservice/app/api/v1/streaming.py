"""
Endpoints de llamadas 1 a 1.

Regla de negocio central:
  - Solo el CLIENTE puede iniciar una llamada → 403 para proveedores.
  - El token Agora se genera SOLO al aceptar; NUNCA viaja por FCM.
  - Todas las transiciones de estado son atómicas (UPDATE ... RETURNING).

Flujo completo:
  1. POST /streaming/call/initiate    → cliente inicia, proveedor recibe FCM (sin token)
  2. POST /streaming/call/{id}/accept → proveedor acepta, recibe {channel, token, app_id, uid}
  3. GET  /streaming/call/{id}/token  → cliente obtiene su  {channel, token, app_id, uid}
  4. POST /streaming/call/{id}/reject → proveedor rechaza
  5. POST /streaming/call/{id}/end    → cualquiera finaliza
  6. GET  /streaming/call/{id}/status → consultar estado actual
"""

import asyncio
import logging
import uuid

from fastapi import (
    APIRouter,
    BackgroundTasks,
    Depends,
    HTTPException,
    Query,
    WebSocket,
    WebSocketDisconnect,
    status,
)
from pydantic import BaseModel
from sqlalchemy.orm import Session

from tdservice.app.core.database import SessionLocal, get_db
from tdservice.app.core.security import (
    WEBSOCKET_PROTOCOL_VERSION,
    decode_access_token,
    get_client,
    get_current_user,
    get_provider,
)
from tdservice.app.models import Usuario
from tdservice.app.models.Cliente import Cliente as ClienteModel
from tdservice.app.models.Suscripcion import SuscripcionNegocio
from tdservice.app.models.Chat import Conversacion
from tdservice.app.utils.launch_bonus import resolve_subscription_local
from tdservice.app.models.Llamada import EstadoLlamada, Llamada
from tdservice.app.repository.moderacion_repository import is_blocked
from tdservice.app.services.call_ws_service import (
    CALL_WS_PING_TIMEOUT,
    CALL_WS_TIMER_INTERVAL,
    call_manager,
)
from tdservice.app.services.llamada_service import (
    LlamadaService,
    ws_notify_call_message,
)

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/streaming", tags=["streaming"])


async def _broadcast_timer(call_id: str) -> None:
    """Emite timer_sync cada CALL_WS_TIMER_INTERVAL s mientras la llamada esté activa.

    Usa su propia Session (no la del handler WS que la creó): esta tarea corre
    concurrente al loop de mensajes de esa misma conexión, que también hace
    consultas con `db` (request_timer_sync, request_token_renewal). Una
    Session síncrona de SQLAlchemy no está pensada para que dos tareas
    asyncio independientes la usen a la vez — un error sin rollback acá
    (el except de abajo lo traga en silencio) dejaría la transacción
    compartida inutilizable también para el loop principal. Mismo patrón que
    timeout_watcher()/handle_participant_disconnect() en LlamadaService.
    """
    while True:
        await asyncio.sleep(CALL_WS_TIMER_INTERVAL)
        db = SessionLocal()
        try:
            elapsed = LlamadaService().get_elapsed_seconds(db, call_id)
            if elapsed is not None:
                await call_manager.broadcast(call_id, {
                    "type": "timer_sync",
                    "elapsed_seconds": elapsed,
                })
        except Exception:
            pass  # El WS handler cancela esta tarea al cerrarse
        finally:
            db.close()


# ---------------------------------------------------------------------------
# Schemas de respuesta
# ---------------------------------------------------------------------------

class InitiateCallResponse(BaseModel):
    call_id: str


class TokenResponse(BaseModel):
    channel: str
    token: str
    app_id: str
    uid: int


class CallStatusResponse(BaseModel):
    call_id: str
    estado: str


# ---------------------------------------------------------------------------
# Endpoints
# ---------------------------------------------------------------------------

@router.post(
    "/call/initiate",
    response_model=InitiateCallResponse,
    status_code=status.HTTP_201_CREATED,
    summary="[CLIENTE] Iniciar llamada al proveedor",
)
async def initiate_call(
    proveedor_usuario_id: int,
    background_tasks: BackgroundTasks,
    conversacion_id: int | None = None,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> InitiateCallResponse:
    """
    Crea la llamada, envía FCM al proveedor y programa el timeout de 30 s.
    403 si el usuario autenticado no es cliente.
    Si se pasa conversacion_id, registra la llamada como mensaje en el chat.
    """
    # Verificar rol cliente y retornar 403 explícito (no 404) para proveedores
    cliente = db.query(ClienteModel).filter(
        ClienteModel.usuario_id == current_user.id
    ).first()
    if not cliente:
        logger.warning(
            "call_initiate_forbidden usuario_id=%s no es cliente", current_user.id
        )
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Solo los clientes pueden iniciar llamadas",
        )

    # Mismo bloqueo de moderación que el chat (moderacion_repository): si
    # cualquiera de las dos partes bloqueó a la otra, tampoco hay llamada.
    if is_blocked(db, current_user.id, proveedor_usuario_id):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="No puedes llamar a este usuario",
        )

    llamada = LlamadaService().initiate_call(
        db, cliente, proveedor_usuario_id, conversacion_id
    )
    background_tasks.add_task(LlamadaService().timeout_watcher, str(llamada.call_id))

    if llamada.chat_mensaje_id and conversacion_id:
        await ws_notify_call_message(
            db, llamada.chat_mensaje_id, conversacion_id, is_new=True
        )

    return InitiateCallResponse(call_id=str(llamada.call_id))


@router.post(
    "/call/{call_id}/accept",
    response_model=TokenResponse,
    summary="[PROVEEDOR] Aceptar llamada — recibe token Agora",
)
async def accept_call(
    call_id: str,
    dispositivo_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> TokenResponse:
    """
    Acepta la llamada de forma atómica.
    Token Agora generado aquí por primera vez — nunca antes ni en FCM.
    409 si otro dispositivo ya aceptó.
    Notifica al cliente por WS (sin esperar FCM).
    """
    proveedor = get_provider(db, current_user)
    try:
        call_uuid = uuid.UUID(call_id)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail="Identificador de llamada inválido") from exc
    llamada = db.query(Llamada).filter(Llamada.call_id == call_uuid, Llamada.proveedor_id == proveedor.id).first()
    if llamada is None:
        raise HTTPException(status_code=404, detail="Llamada no encontrada")
    conversation = db.query(Conversacion).filter(Conversacion.id == llamada.conversacion_id).first() if llamada.conversacion_id else None
    requested = conversation.oferta.local_id if conversation and conversation.oferta else None
    try:
        local_id = resolve_subscription_local(db, proveedor.id, requested, current_user.local_operado_id)
    except PermissionError as exc:
        raise HTTPException(status_code=403, detail=str(exc)) from exc
    suscripcion = db.query(SuscripcionNegocio).filter(SuscripcionNegocio.local_id == local_id).first()
    if not suscripcion or not suscripcion.permite_ofertar:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Tu cuenta de negocio no está activa. No puedes aceptar videollamadas por ahora.",
        )
    result = LlamadaService().accept_call(db, proveedor, call_id, dispositivo_id)
    cliente_uid = result.pop("cliente_usuario_id", None)
    if cliente_uid:
        await call_manager.send(call_id, cliente_uid, {"type": "call_accepted"})
    return TokenResponse(**result)


@router.get(
    "/call/{call_id}/token",
    response_model=TokenResponse,
    summary="[CLIENTE] Obtener token Agora tras aceptación del proveedor",
)
def get_client_token(
    call_id: str,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> TokenResponse:
    """
    Devuelve token Agora al cliente.
    Solo disponible en estado connecting o active.
    """
    cliente = get_client(db, current_user)
    result = LlamadaService().get_client_token(db, cliente, call_id)
    return TokenResponse(**result)


@router.post(
    "/call/{call_id}/reject",
    status_code=status.HTTP_204_NO_CONTENT,
    summary="[PROVEEDOR] Rechazar llamada entrante",
)
async def reject_call(
    call_id: str,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> None:
    proveedor = get_provider(db, current_user)
    chat_ids = LlamadaService().reject_call(db, proveedor, call_id)
    await call_manager.broadcast(call_id, {"type": "call_ended", "reason": "rejected"})
    await call_manager.close_call(call_id, "rejected")
    if chat_ids:
        await ws_notify_call_message(db, chat_ids[0], chat_ids[1], is_new=False)


@router.post(
    "/call/{call_id}/end",
    status_code=status.HTTP_204_NO_CONTENT,
    summary="Finalizar llamada activa (cliente o proveedor)",
)
async def end_call(
    call_id: str,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> None:
    chat_ids = LlamadaService().end_call(db, current_user.id, call_id)
    await call_manager.broadcast(call_id, {"type": "call_ended", "reason": "ended"})
    await call_manager.close_call(call_id, "ended")
    if chat_ids:
        await ws_notify_call_message(db, chat_ids[0], chat_ids[1], is_new=False)


@router.get(
    "/call/{call_id}/status",
    response_model=CallStatusResponse,
    summary="Consultar estado actual de la llamada",
)
def get_call_status(
    call_id: str,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> CallStatusResponse:
    llamada = LlamadaService().get_status(db, call_id)
    if not llamada:
        raise HTTPException(status_code=404, detail="Llamada no encontrada")
    return CallStatusResponse(call_id=call_id, estado=llamada.estado.value)


@router.websocket("/call/{call_id}/ws")
async def call_websocket(
    call_id: str,
    websocket: WebSocket,
    token: str | None = Query(None),
    db: Session = Depends(get_db),
) -> None:
    """
    Canal de señalización de vida corta por llamada.

    Se activa al iniciar o al recibir incoming_call y se cierra al finalizar.
    Auth: Authorization: Bearer <JWT> en header (o ?token=<JWT> como fallback).

    Mensajes Cliente → Servidor:
      {"type": "ping"}
      {"type": "request_timer_sync"}
      {"type": "request_token_renewal"}

    Mensajes Servidor → Cliente:
      {"type": "session_state", "call_id", "estado", "elapsed_seconds"}
      {"type": "timer_sync", "elapsed_seconds"}
      {"type": "token_renewed", "token"}
      {"type": "call_ended", "reason"}
      {"type": "peer_connected", "user_id"}
      {"type": "peer_disconnected"}
      {"type": "pong"}
    """
    # ── Auth ────────────────────────────────────────────────────────────────
    auth_header = websocket.headers.get("authorization", "")
    resolved_token = token
    if auth_header.lower().startswith("bearer "):
        resolved_token = auth_header.split(" ", 1)[1].strip()
    if not resolved_token:
        await websocket.close(code=4001, reason="Token requerido")
        return
    try:
        payload = decode_access_token(resolved_token)
        user_id = int(payload["sub"])
    except Exception:
        await websocket.close(code=4001, reason="Token inválido")
        return
    if payload.get("websocket_protocol_version") != WEBSOCKET_PROTOCOL_VERSION:
        await websocket.close(code=4004, reason="Protocol version mismatch")
        return

    # ── Validar call_id y participación ─────────────────────────────────────
    try:
        call_uuid = uuid.UUID(call_id)
    except ValueError:
        await websocket.close(code=4040, reason="call_id inválido")
        return

    llamada = db.query(Llamada).filter(Llamada.call_id == call_uuid).first()
    if not llamada:
        await websocket.close(code=4040, reason="Llamada no encontrada")
        return

    is_participant = (
        llamada.cliente.usuario_id == user_id
        or llamada.proveedor.usuario_id == user_id
    )
    if not is_participant:
        await websocket.close(code=4003, reason="No autorizado para esta llamada")
        return

    _ESTADOS_TERMINALES = {EstadoLlamada.ENDED, EstadoLlamada.REJECTED, EstadoLlamada.TIMEOUT}
    if llamada.estado in _ESTADOS_TERMINALES:
        await websocket.close(code=4010, reason="Llamada finalizada")
        return

    # ── Conectar ────────────────────────────────────────────────────────────
    accepted = await call_manager.connect(call_id, user_id, websocket)
    if not accepted:
        await websocket.close(code=4029, reason="Demasiados intentos de reconexión")
        return

    state_msg = LlamadaService().get_session_state(db, call_id)
    if state_msg:
        await call_manager.send(call_id, user_id, state_msg)

    await call_manager.broadcast(call_id, {"type": "peer_connected", "user_id": user_id})

    # ── Timer automático (servidor es la fuente de verdad del contador) ──────
    timer_task = asyncio.create_task(_broadcast_timer(call_id))

    # ── Loop de mensajes ────────────────────────────────────────────────────
    try:
        while True:
            try:
                data = await asyncio.wait_for(
                    websocket.receive_json(),
                    timeout=float(CALL_WS_PING_TIMEOUT),
                )
            except TimeoutError:
                break

            msg_type = data.get("type")

            if msg_type == "ping":
                await call_manager.send(call_id, user_id, {"type": "pong"})

            elif msg_type == "request_timer_sync":
                # expire_all(): `db` vive durante toda la conexión WS (puede ser
                # horas) y nunca hace commit, así que SQLAlchemy sigue devolviendo
                # el objeto Llamada cacheado desde el connect original — sin esto,
                # una llamada que aún no estaba ACTIVE cuando el WS se conectó
                # parecería seguir así para siempre en esta sesión, aunque el
                # estado real ya haya cambiado (accept_call corre en otra sesión).
                db.expire_all()
                elapsed = LlamadaService().get_elapsed_seconds(db, call_id)
                if elapsed is not None:
                    await call_manager.broadcast(call_id, {
                        "type": "timer_sync",
                        "elapsed_seconds": elapsed,
                    })

            elif msg_type == "request_token_renewal":
                # Mismo motivo que arriba: sin refrescar, renew_agora_token()
                # podría seguir viendo un estado != ACTIVE cacheado y negar
                # silenciosamente la renovación del token cuando el original
                # expira, cortando la llamada sin aviso.
                db.expire_all()
                new_token = LlamadaService().renew_agora_token(db, call_id, user_id)
                if new_token:
                    await call_manager.send(call_id, user_id, {
                        "type": "token_renewed",
                        "token": new_token,
                    })

    except WebSocketDisconnect:
        pass

    finally:
        timer_task.cancel()
        await call_manager.disconnect(call_id, user_id)
        await call_manager.broadcast(call_id, {"type": "peer_disconnected"})
        grace = asyncio.create_task(
            LlamadaService().handle_participant_disconnect(call_id, user_id, SessionLocal)
        )
        call_manager.register_grace_task(call_id, user_id, grace)
