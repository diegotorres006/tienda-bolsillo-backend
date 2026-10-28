"""
chat.py — API REST + WebSocket para el sistema de chat.

Endpoints REST:
  POST   /chat/conversaciones               Crear/obtener conversación (solo cliente)
  GET    /chat/conversaciones               Listar conversaciones del usuario autenticado
  GET    /chat/conversaciones/{id}          Detalle de conversación
  GET    /chat/conversaciones/{id}/mensajes Historial paginado de mensajes
  POST   /chat/conversaciones/{id}/mensajes Enviar mensaje vía REST (fallback)
  POST   /chat/conversaciones/{id}/read     Marcar mensajes como leídos
  GET    /chat/unread-count                 Total de mensajes no leídos

WebSocket:
  WS /chat/ws?token=<JWT>
    Protocolo JSON bidireccional:
    Cliente → Server: subscribe, unsubscribe, send_message, mark_read, ping
    Server → Cliente: new_message, chat_notification, error, pong, subscribed
"""

import json
import logging
import os

from fastapi import (
    APIRouter,
    Depends,
    HTTPException,
    Query,
    Request,
    Response,
    WebSocket,
    WebSocketDisconnect,
    status,
)
from jose import JWTError
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.security import (
    WEBSOCKET_PROTOCOL_VERSION,
    decode_access_token,
    get_client,
    get_current_user,
)
from tdservice.app.models.Cliente import Cliente
from tdservice.app.models.Proveedor import Proveedor
from tdservice.app.models.Usuario import Usuario
from tdservice.app.repository.chat_repository import (
    count_mensajes_no_leidos,
    count_total_no_leidos_cliente,
    count_total_no_leidos_proveedor,
    get_conversacion_by_id,
)
from tdservice.app.repository.moderacion_repository import is_blocked
from tdservice.app.schemas.chat import (
    ConversacionCreateRequest,
    ConversacionResponse,
    MensajeCreateRequest,
    MensajeResponse,
    PaginatedConversacionesResponse,
    PaginatedMensajesResponse,
    UnreadCountResponse,
)
from tdservice.app.services.chat_service import (
    _serialize_conversacion,
    _serialize_mensaje,
    get_chat_service,
    manager,
)
from tdservice.app.services.interfaces.chat_service import IChatService
from tdservice.app.utils.imagen_policy import CATALOGO, validar_imagen_base64
from tdservice.app.utils.imagen_response import respuesta_imagen

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/chat", tags=["Chat"])

ALLOW_LEGACY_WS_QUERY_TOKEN = os.getenv(
    "ALLOW_LEGACY_WS_QUERY_TOKEN", "false"
).strip().lower() in {"1", "true", "yes", "on"}


# ─────────────────────────────────────────────────────────────────────────────
# Helper: detectar rol del usuario autenticado
# ─────────────────────────────────────────────────────────────────────────────

def _get_user_ids(
    current_user: Usuario,
    db: Session,
) -> tuple[int | None, int | None, int | None]:
    """
    Retorna (cliente_id, proveedor_id, proveedor_usuario_id).
    Determina si el usuario es cliente o proveedor.
    """
    cliente = db.query(Cliente).filter(Cliente.usuario_id == current_user.id).first()
    if cliente:
        return cliente.id, None, None

    proveedor = db.query(Proveedor).filter(Proveedor.usuario_id == current_user.id).first()
    if proveedor:
        return None, proveedor.id, proveedor.usuario_id

    return None, None, None


# ─────────────────────────────────────────────────────────────────────────────
# REST Endpoints
# ─────────────────────────────────────────────────────────────────────────────

@router.post(
    "/conversaciones",
    status_code=status.HTTP_201_CREATED,
    response_model=ConversacionResponse,
    summary="Crear o recuperar conversación (solo cliente)",
)
def crear_conversacion(
    payload: ConversacionCreateRequest,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    chat_service: IChatService = Depends(get_chat_service),
):
    """Solo el cliente puede iniciar una conversación."""
    cliente = get_client(current_user=current_user, db=db)

    proveedor = (
        db.query(Proveedor).filter(Proveedor.id == payload.proveedor_id).first()
    )
    if proveedor and is_blocked(db, current_user.id, proveedor.usuario_id):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="No puedes iniciar una conversación con este usuario",
        )

    conv, _ = chat_service.get_or_create(
        db=db,
        oferta_id=payload.oferta_id,
        cliente_id=cliente.id,
        proveedor_id=payload.proveedor_id,
    )
    unread = count_mensajes_no_leidos(db, conv.id, "CLIENTE")
    return _serialize_conversacion(conv, "CLIENTE", unread)


@router.get(
    "/conversaciones",
    response_model=PaginatedConversacionesResponse,
    summary="Listar conversaciones del usuario autenticado",
)
def listar_conversaciones(
    page: int = Query(default=1, ge=1),
    limit: int = Query(default=20, ge=1, le=100),
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    chat_service: IChatService = Depends(get_chat_service),
):
    cliente_id, proveedor_id, _ = _get_user_ids(current_user, db)

    if cliente_id is not None:
        result = chat_service.list_for_cliente(db, cliente_id, page, limit)
        rol = "CLIENTE"
        dest_tipo = "CLIENTE"
    elif proveedor_id is not None:
        result = chat_service.list_for_proveedor(db, proveedor_id, page, limit)
        rol = "PROVEEDOR"
        dest_tipo = "PROVEEDOR"
    else:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Usuario no tiene perfil de cliente ni proveedor",
        )

    serialized = []
    for conv in result["items"]:
        unread = count_mensajes_no_leidos(db, conv.id, dest_tipo)
        serialized.append(_serialize_conversacion(conv, rol, unread))

    return {
        "items": serialized,
        "total": result["total"],
        "page": result["page"],
        "limit": result["limit"],
        "total_pages": result["total_pages"],
        "unread_total": result["unread_total"],
    }


@router.get(
    "/conversaciones/{conversacion_id}",
    response_model=ConversacionResponse,
    summary="Detalle de conversación",
)
def detalle_conversacion(
    conversacion_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    chat_service: IChatService = Depends(get_chat_service),
):
    cliente_id, proveedor_id, _ = _get_user_ids(current_user, db)
    conv, role = chat_service.get_conversacion_for_user(
        db, conversacion_id, cliente_id, proveedor_id
    )
    unread = count_mensajes_no_leidos(db, conv.id, role)
    return _serialize_conversacion(conv, role, unread)


@router.get(
    "/conversaciones/{conversacion_id}/mensajes",
    response_model=PaginatedMensajesResponse,
    summary="Historial paginado de mensajes",
)
def listar_mensajes(
    conversacion_id: int,
    page: int = Query(default=1, ge=1),
    limit: int = Query(default=50, ge=1, le=100),
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    chat_service: IChatService = Depends(get_chat_service),
):
    cliente_id, proveedor_id, _ = _get_user_ids(current_user, db)
    result = chat_service.get_mensajes(
        db, conversacion_id, cliente_id, proveedor_id, page, limit
    )
    return {
        "items": [_serialize_mensaje(m) for m in result["items"]],
        "total": result["total"],
        "page": result["page"],
        "limit": result["limit"],
        "total_pages": result["total_pages"],
    }


@router.get(
    "/mensajes/{mensaje_id}/imagen",
    response_class=Response,
    summary="Obtener la imagen de un mensaje",
    description=(
        "Los bytes de la imagen de un mensaje, con su propio Content-Type y "
        "un ETag. El historial devuelve solo los mensajes: incrustar las "
        "fotos hacía que abrir un chat con veinte bajara las veinte."
    ),
    responses={
        200: {"description": "Imagen encontrada", "content": {"image/*": {}}},
        304: {"description": "El cliente ya tiene esta versión de la imagen"},
        404: {"description": "El mensaje no existe o no tiene imagen"},
    },
)
def obtener_imagen_mensaje(
    mensaje_id: int,
    request: Request,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    chat_service: IChatService = Depends(get_chat_service),
) -> Response:
    cliente_id, proveedor_id, _ = _get_user_ids(current_user, db)
    contenido, mime = chat_service.get_mensaje_imagen(
        db, mensaje_id, cliente_id, proveedor_id
    )
    return respuesta_imagen(contenido, mime, request)


@router.post(
    "/conversaciones/{conversacion_id}/mensajes",
    status_code=status.HTTP_201_CREATED,
    response_model=MensajeResponse,
    summary="Enviar mensaje (REST fallback)",
)
async def enviar_mensaje_rest(
    conversacion_id: int,
    payload: MensajeCreateRequest,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    chat_service: IChatService = Depends(get_chat_service),
):
    """
    Endpoint REST para enviar mensajes.
    Útil cuando el WS no está disponible (fallo de conexión, etc.).
    La entrega al destinatario se realiza igual (WS si activo, FCM si no).
    """
    cliente_id, proveedor_id, _ = _get_user_ids(current_user, db)
    msg = await chat_service.send_message(
        db=db,
        conversacion_id=conversacion_id,
        remitente_usuario_id=current_user.id,
        cliente_id=cliente_id,
        proveedor_id=proveedor_id,
        contenido=payload.contenido,
        tipo_contenido=payload.tipo_contenido,
        imagen_base64=payload.imagen_base64,
    )
    return _serialize_mensaje(msg)


@router.post(
    "/conversaciones/{conversacion_id}/read",
    status_code=status.HTTP_204_NO_CONTENT,
    summary="Marcar mensajes de la conversación como leídos",
)
def marcar_leidos(
    conversacion_id: int,
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    chat_service: IChatService = Depends(get_chat_service),
):
    cliente_id, proveedor_id, _ = _get_user_ids(current_user, db)
    chat_service.mark_read(db, conversacion_id, cliente_id, proveedor_id)


@router.get(
    "/unread-count",
    response_model=UnreadCountResponse,
    summary="Total de mensajes no leídos del usuario",
)
def unread_count(
    current_user: Usuario = Depends(get_current_user),
    db: Session = Depends(get_db),
    chat_service: IChatService = Depends(get_chat_service),
):
    cliente_id, proveedor_id, _ = _get_user_ids(current_user, db)
    if cliente_id is not None:
        count = count_total_no_leidos_cliente(db, cliente_id)
    elif proveedor_id is not None:
        count = count_total_no_leidos_proveedor(db, proveedor_id)
    else:
        count = 0
    return {"unread_count": count}


# ─────────────────────────────────────────────────────────────────────────────
# WebSocket Endpoint
# ─────────────────────────────────────────────────────────────────────────────

@router.websocket("/ws")
async def websocket_chat(
    websocket: WebSocket,
    token: str | None = Query(None, description="JWT de autenticación (legacy)"),
    db: Session = Depends(get_db),
    chat_service: IChatService = Depends(get_chat_service),
):
    """
    WebSocket único por usuario.

    Autenticación: header Authorization: Bearer <JWT>.
    El query param ?token= se mantiene solo para compatibilidad legacy opcional.
    Protocolo: JSON bidireccional.

    Mensajes del cliente:
      {"type": "subscribe",      "conversacion_id": 123}
      {"type": "unsubscribe"}
      {"type": "send_message",   "conversacion_id": 123, "contenido": "..."}
      {"type": "mark_read",      "conversacion_id": 123}
      {"type": "ping"}

    Mensajes del servidor:
      {"type": "subscribed",       "conversacion_id": 123}
      {"type": "new_message",      "conversacion_id": 123, "mensaje": {...}}
      {"type": "chat_notification","conversacion_id": 123, "preview": "...", "sender_name": "..."}
      {"type": "error",            "code": "...", "message": "..."}
      {"type": "pong"}
    """
    # ── Autenticación ─────────────────────────────────────────────────────────
    auth_header = websocket.headers.get("authorization", "")
    resolved_token: str | None = None
    if auth_header.lower().startswith("bearer "):
        resolved_token = auth_header.split(" ", 1)[1].strip()
    elif token and ALLOW_LEGACY_WS_QUERY_TOKEN:
        resolved_token = token

    if not resolved_token:
        await websocket.close(code=4001, reason="Falta token Bearer")
        return

    try:
        payload = decode_access_token(resolved_token)
    except JWTError:
        await websocket.close(code=4001, reason="Token inválido")
        return

    user_id_str = payload.get("sub")
    if not user_id_str:
        await websocket.close(code=4001, reason="Token sin subject")
        return

    try:
        user_id = int(user_id_str)
    except (ValueError, TypeError):
        await websocket.close(code=4001, reason="Token inválido")
        return

    usuario = db.query(Usuario).filter(Usuario.id == user_id).first()
    if not usuario or usuario.estado.value == "INACTIVO":
        await websocket.close(code=4003, reason="Usuario inactivo o no encontrado")
        return

    client_ws_version = payload.get("websocket_protocol_version")
    if client_ws_version != WEBSOCKET_PROTOCOL_VERSION:
        await websocket.close(code=4004, reason=f"Versión de protocolo WebSocket incompatible. Esperada: {WEBSOCKET_PROTOCOL_VERSION}, Recibida: {client_ws_version}")
        return

    cliente_id, proveedor_id, _ = _get_user_ids(usuario, db)
    if cliente_id is None and proveedor_id is None:
        await websocket.close(code=4003, reason="Sin perfil de cliente ni proveedor")
        return

    # ── Conectar ──────────────────────────────────────────────────────────────
    await manager.connect(user_id, websocket)

    try:
        while True:
            raw = await websocket.receive_text()
            try:
                data = json.loads(raw)
            except json.JSONDecodeError:
                await websocket.send_json({"type": "error", "code": "INVALID_JSON",
                                           "message": "Formato JSON inválido"})
                continue

            msg_type = data.get("type", "")

            if msg_type == "ping":
                await websocket.send_json({"type": "pong"})

            elif msg_type == "subscribe":
                conv_id = data.get("conversacion_id")
                if not isinstance(conv_id, int):
                    await websocket.send_json({"type": "error", "code": "MISSING_FIELD",
                                               "message": "conversacion_id requerido"})
                    continue
                # Validar que el usuario es participante
                conv = get_conversacion_by_id(db, conv_id)
                if not conv:
                    await websocket.send_json({"type": "error", "code": "NOT_FOUND",
                                               "message": "Conversación no encontrada"})
                    continue
                if (cliente_id is not None and conv.cliente_id != cliente_id) or \
                   (proveedor_id is not None and conv.proveedor_id != proveedor_id):
                    await websocket.send_json({"type": "error", "code": "FORBIDDEN",
                                               "message": "No eres participante"})
                    continue
                manager.subscribe(user_id, conv_id)
                await websocket.send_json({"type": "subscribed", "conversacion_id": conv_id})

            elif msg_type == "unsubscribe":
                manager.unsubscribe(user_id)

            elif msg_type == "send_message":
                conv_id = data.get("conversacion_id")
                tipo = data.get("tipo_contenido", "TEXT")
                contenido_raw = data.get("contenido", "")
                contenido = contenido_raw.strip() if isinstance(contenido_raw, str) else ""
                imagen_base64 = data.get("imagen_base64")

                if not isinstance(conv_id, int):
                    await websocket.send_json({"type": "error", "code": "MISSING_FIELD",
                                               "message": "conversacion_id requerido"})
                    continue

                if tipo == "IMAGE":
                    if not imagen_base64:
                        await websocket.send_json({"type": "error", "code": "MISSING_FIELD",
                                                   "message": "imagen_base64 requerido para tipo IMAGE"})
                        continue
                    try:
                        imagen_base64 = validar_imagen_base64(imagen_base64, CATALOGO)
                    except ValueError as exc:
                        await websocket.send_json({"type": "error", "code": "IMAGE_TOO_LARGE",
                                                   "message": str(exc)})
                        continue
                else:
                    if not contenido:
                        await websocket.send_json({"type": "error", "code": "MISSING_FIELD",
                                                   "message": "contenido requerido"})
                        continue
                    if len(contenido) > 4000:
                        await websocket.send_json({"type": "error", "code": "TOO_LONG",
                                                   "message": "Mensaje muy largo (max 4000 chars)"})
                        continue

                try:
                    msg = await chat_service.send_message(
                        db=db,
                        conversacion_id=conv_id,
                        remitente_usuario_id=user_id,
                        cliente_id=cliente_id,
                        proveedor_id=proveedor_id,
                        contenido=contenido or None,
                        tipo_contenido=tipo,
                        imagen_base64=imagen_base64,
                    )
                    await websocket.send_json({
                        "type": "message_sent",
                        "mensaje": _serialize_mensaje(msg),
                    })
                except HTTPException as exc:
                    await websocket.send_json({
                        "type": "error",
                        "code": str(exc.status_code),
                        "message": exc.detail,
                    })
                except Exception:
                    logger.exception("ws_send_message_error user_id=%s", user_id)
                    await websocket.send_json({"type": "error", "code": "INTERNAL",
                                               "message": "Error interno"})

            elif msg_type == "mark_read":
                conv_id = data.get("conversacion_id")
                if not isinstance(conv_id, int):
                    continue
                try:
                    chat_service.mark_read(db, conv_id, cliente_id, proveedor_id)
                except HTTPException:
                    pass

            else:
                await websocket.send_json({"type": "error", "code": "UNKNOWN_TYPE",
                                           "message": f"Tipo '{msg_type}' no reconocido"})

    except WebSocketDisconnect:
        logger.info("ws_disconnect user_id=%s", user_id)
    except Exception:
        logger.exception("ws_unexpected_error user_id=%s", user_id)
    finally:
        manager.disconnect(user_id, websocket)
