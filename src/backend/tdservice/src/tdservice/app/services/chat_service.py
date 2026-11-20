"""
chat_service.py — Lógica de negocio para el sistema de chat.

Responsabilidades:
  1. Validación de acceso y permisos.
  2. Creación/obtención de conversaciones.
  3. Envío de mensajes (validación de reglas + persistencia).
  4. Rate limiting en memoria (30 msg / 60 s por usuario).
  5. ChatConnectionManager: gestión de conexiones WebSocket activas.
  6. Decisión WS vs FCM para entrega de mensajes.
  7. Bloqueo de conversaciones al aceptar/cerrar solicitudes.
"""

import asyncio
import logging

# Event loop principal — se setea en api.py lifespan para scheduling desde threads síncronos
_main_loop: asyncio.AbstractEventLoop | None = None


def _schedule_notify(coro) -> None:
    """Programa una notificación desde un hilo síncrono."""
    loop = _main_loop
    if loop is not None and loop.is_running():
        try:
            asyncio.run_coroutine_threadsafe(coro, loop)
            return
        except RuntimeError:
            # El loop puede cerrarse entre is_running() y el encolado.
            pass
    coro.close()
    logging.getLogger(__name__).warning(
        "_schedule_notify: main loop no disponible, notificación omitida"
    )

from datetime import UTC, datetime

from fastapi import HTTPException, WebSocket, status
from sqlalchemy.orm import Session

from tdservice.app.core.config import DB_CONFIG
from tdservice.app.core.events import NotificationDispatchEvent, event_bus
from tdservice.app.core.rate_limit import check_rate_limit
from tdservice.app.models.Chat import Conversacion, Mensaje
from tdservice.app.models.Oferta import Oferta
from tdservice.app.repository.chat_repository import (
    bloquear_chats_post_aceptacion_expirados,
    bloquear_conversaciones_por_solicitud,
    bloquear_todas_conversaciones_solicitud,
    count_total_no_leidos_cliente,
    count_total_no_leidos_proveedor,
    create_mensaje,
    get_conversacion_by_id,
    get_conversacion_by_oferta_id,
    get_conversaciones_by_cliente,
    get_conversaciones_by_proveedor,
    get_conversaciones_by_solicitud_id,
    get_mensaje_by_id,
    get_mensajes_paginados,
    get_or_create_conversacion,
    marcar_chat_aceptado,
    marcar_conversacion_iniciada,
    marcar_mensajes_leidos,
    touch_conversacion,
)
from tdservice.app.repository.moderacion_repository import is_blocked
from tdservice.app.services.interfaces.chat_connection_manager import (
    IChatConnectionManager,
)
from tdservice.app.services.interfaces.chat_service import IChatService
from tdservice.app.services.notificacion_service import NotificacionService
from tdservice.app.utils.imagen_policy import desde_base64

logger = logging.getLogger(__name__)


def _check_rate_limit(user_id: int) -> None:
    """Lanza HTTPException 429 si el usuario supera el rate limit de mensajes."""
    rate_max = DB_CONFIG.chat_rate_limit_max
    rate_window = DB_CONFIG.chat_rate_limit_window_segundos
    check_rate_limit(
        f"chat-mensaje:{user_id}",
        max_requests=rate_max,
        window_segundos=rate_window,
        mensaje=f"Límite de mensajes alcanzado. Máximo {rate_max} "
                f"mensajes por {rate_window} segundos.",
    )


# ─────────────────────────────────────────────────────────────────────────────
# WebSocket Connection Manager
# ─────────────────────────────────────────────────────────────────────────────

class ChatConnectionManager(IChatConnectionManager):
    """
    Gestiona las conexiones WebSocket activas para el chat. Un mismo
    usuario puede tener varias conexiones vivas a la vez (multi-pestaña,
    multi-dispositivo): todas reciben los mensajes en vivo, y cerrar una
    no afecta a las demás.

    Modos:
      - "ligero": usuario conectado pero no dentro de ningún chat.
                  Recibe notificaciones de nuevos mensajes en cualquier
                  conversación suya.
      - "activo": usuario suscrito a una conversación específica.
                  Recibe mensajes en tiempo real.
    """

    def __init__(self) -> None:
        self._connections: dict[int, set[WebSocket]] = {}
        # user_id → conversacion_id activa | None (ligero) -- por usuario,
        # no por conexión: todas sus pestañas/dispositivos comparten el
        # mismo estado de "qué chat está mirando ahora".
        self._active_chat: dict[int, int | None] = {}

    async def connect(self, user_id: int, websocket: WebSocket) -> None:
        await websocket.accept()
        self._connections.setdefault(user_id, set()).add(websocket)
        self._active_chat.setdefault(user_id, None)
        logger.info(
            "ws_connected user_id=%s conexiones_activas=%d",
            user_id, len(self._connections[user_id]),
        )

    def disconnect(self, user_id: int, websocket: WebSocket) -> None:
        """Quita solo esta conexión. El estado de "qué chat está mirando"
        recién se limpia cuando no le queda ninguna conexión viva."""
        conexiones = self._connections.get(user_id)
        if conexiones is None:
            return
        conexiones.discard(websocket)
        if not conexiones:
            self._connections.pop(user_id, None)
            self._active_chat.pop(user_id, None)
        logger.info(
            "ws_disconnected user_id=%s conexiones_restantes=%d",
            user_id, len(conexiones),
        )

    def subscribe(self, user_id: int, conversacion_id: int) -> None:
        if user_id in self._connections:
            self._active_chat[user_id] = conversacion_id
            logger.debug("ws_subscribe user_id=%s conv=%s", user_id, conversacion_id)

    def unsubscribe(self, user_id: int) -> None:
        if user_id in self._connections:
            self._active_chat[user_id] = None
            logger.debug("ws_unsubscribe user_id=%s", user_id)

    def has_connection(self, user_id: int) -> bool:
        return bool(self._connections.get(user_id))

    def is_watching_chat(self, user_id: int, conversacion_id: int) -> bool:
        return self._active_chat.get(user_id) == conversacion_id

    async def send_to_user(self, user_id: int, payload: dict) -> bool:
        """
        Envía un payload JSON a todas las conexiones activas del usuario.
        Retorna True si se entregó al menos a una; False si no había
        ninguna o todas fallaron.
        """
        conexiones = self._connections.get(user_id)
        if not conexiones:
            return False
        entregado = False
        for ws in list(conexiones):
            try:
                await ws.send_json(payload)
                entregado = True
            except Exception as exc:
                logger.warning("ws_send_failed user_id=%s error=%s", user_id, exc)
                self.disconnect(user_id, ws)
        return entregado

    async def broadcast_to_chat(
        self,
        conversacion_id: int,
        participantes: list[int],
        payload: dict,
    ) -> None:
        """Envía a todos los participantes que tengan ese chat abierto."""
        for uid in participantes:
            if self.is_watching_chat(uid, conversacion_id):
                await self.send_to_user(uid, payload)


# Instancia global del manager (singleton de proceso)
manager = ChatConnectionManager()


def get_chat_connection_manager() -> IChatConnectionManager:
    return manager


# ─────────────────────────────────────────────────────────────────────────────
# ─────────────────────────────────────────────────────────────────────────────

class ChatService(IChatService):

    # ── Validaciones ─────────────────────────────────────────────────────────

    def _get_oferta_validated(self, db: Session, oferta_id: int) -> Oferta:
        oferta = db.query(Oferta).filter(Oferta.id == oferta_id).first()
        if not oferta:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Oferta no encontrada",
            )
        return oferta

    def _validate_participante(
        self,
        conversacion: Conversacion,
        cliente_id: int | None,
        proveedor_id: int | None,
    ) -> str:
        """
        Valida que el usuario es participante de la conversación.
        Retorna 'CLIENTE' o 'PROVEEDOR'.
        """
        if cliente_id is not None and conversacion.cliente_id == cliente_id:
            return "CLIENTE"
        if proveedor_id is not None and conversacion.proveedor_id == proveedor_id:
            return "PROVEEDOR"
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="No eres participante de esta conversación",
        )

    def _validate_puede_enviar(
        self,
        conversacion: Conversacion,
        remitente_tipo: str,
        db: Session | None = None,
        remitente_usuario_id: int | None = None,
    ) -> None:
        """Valida reglas de negocio antes de enviar un mensaje."""
        if conversacion.esta_bloqueada:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Esta conversación está bloqueada",
            )

        # Bloqueo de moderación (decisión del usuario, distinto del estado
        # ACTIVA/BLOQUEADA de arriba, que es de ciclo de vida del pedido).
        if db is not None and remitente_usuario_id is not None:
            contraparte_usuario_id = (
                conversacion.proveedor.usuario_id
                if remitente_tipo == "CLIENTE"
                else conversacion.cliente.usuario_id
            )
            if is_blocked(db, remitente_usuario_id, contraparte_usuario_id):
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="No puedes enviar mensajes a este usuario",
                )

        # El proveedor con suscripcion vencida no puede seguir chateando; el
        # cliente nunca se bloquea por esto. El mensaje no menciona planes ni
        # renovación: la app de iOS no puede dirigir a pagos externos (App
        # Store 3.1.1).
        if remitente_tipo == "PROVEEDOR":
            local = conversacion.oferta.local if conversacion.oferta else None
            suscripcion = local.suscripcion if local else None
            if not suscripcion or not suscripcion.permite_ofertar:
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="Tu cuenta de negocio no está activa. No puedes enviar mensajes por ahora.",
                )

        # El chat vive mientras viva el pedido, no un plazo fijo desde que se
        # aceptó la oferta: el plazo viejo lo mataba en plena entrega, que es
        # justo cuando las partes necesitan hablar. El reloj arranca recién
        # cuando el pedido llega a un estado terminal.
        fecha_cierre = self._fecha_cierre_pedido(conversacion.oferta)
        if fecha_cierre is not None:
            from datetime import datetime, timedelta

            from tdservice.app.core.config import DB_CONFIG

            # datetime.utcnow() está deprecado desde Python 3.12; este es el
            # equivalente naive-UTC recomendado (PEP 615).
            delta = datetime.now(UTC).replace(tzinfo=None) - fecha_cierre
            if DB_CONFIG.chat_post_aceptacion_minutos_test is not None:
                expirado = delta >= timedelta(
                    minutes=DB_CONFIG.chat_post_aceptacion_minutos_test
                )
            else:
                expirado = delta.days >= DB_CONFIG.chat_post_aceptacion_dias
            if expirado:
                if db is not None:
                    conversacion.estado = "BLOQUEADA"
                    db.add(conversacion)
                    db.commit()
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="El chat de este pedido ya se cerró",
                )

    @staticmethod
    def _fecha_cierre_pedido(oferta) -> "datetime | None":
        """Cuándo terminó el pedido, o None si sigue en curso.

        Una entrega registrada o en disputa mantiene la oferta en EN_PROCESO
        —solo pasa a COMPLETADA cuando el pedido se cierra—, así que el estado
        de la oferta ya cubre el caso en que más falta hace poder escribirse.
        """
        from tdservice.app.models.enums import ESTADOS_OFERTA_VIVOS

        if oferta is None:
            return None

        if oferta.estado in ESTADOS_OFERTA_VIVOS:
            return None

        # Terminal: el reloj corre desde el último movimiento de la oferta.
        return oferta.updated_at


    # ── Obtener / crear conversación ─────────────────────────────────────────

    def get_or_create(
        self,
        db: Session,
        oferta_id: int,
        cliente_id: int,
        proveedor_id: int,
    ) -> tuple[Conversacion, bool]:
        """
        Solo el cliente puede crear conversaciones.
        Si la conversación ya existe, la devuelve.
        """
        oferta = self._get_oferta_validated(db, oferta_id)
        if oferta.proveedor_id != proveedor_id:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="La oferta no pertenece al proveedor indicado",
            )
        if oferta.solicitud.cliente_id != cliente_id:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="La solicitud de la oferta no te pertenece",
            )
        return get_or_create_conversacion(db, oferta_id, cliente_id, proveedor_id)

    def get_conversacion_for_user(
        self,
        db: Session,
        conversacion_id: int,
        cliente_id: int | None = None,
        proveedor_id: int | None = None,
    ) -> tuple[Conversacion, str]:
        """
        Retorna (conversacion, remitente_tipo).
        Valida que el usuario es participante.
        """
        conv = get_conversacion_by_id(db, conversacion_id)
        if not conv:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Conversación no encontrada",
            )
        role = self._validate_participante(conv, cliente_id, proveedor_id)
        return conv, role

    # ── Enviar mensaje ────────────────────────────────────────────────────────

    async def send_message(
        self,
        db: Session,
        conversacion_id: int,
        remitente_usuario_id: int,
        cliente_id: int | None,
        proveedor_id: int | None,
        contenido: str | None,
        tipo_contenido: str = "TEXT",
        imagen_base64: str | None = None,
    ) -> Mensaje:
        """
        Crea y entrega un mensaje.
        1. Valida permisos y reglas.
        2. Rate limit.
        3. Persiste en DB.
        4. Entrega por WS o FCM.
        5. Notificación persistente (save_safe).
        """
        conv, remitente_tipo = self.get_conversacion_for_user(
            db, conversacion_id, cliente_id, proveedor_id
        )
        self._validate_puede_enviar(
            conv, remitente_tipo, db, remitente_usuario_id=remitente_usuario_id
        )
        _check_rate_limit(remitente_usuario_id)

        if remitente_tipo == "CLIENTE":
            assert cliente_id is not None
            remitente_id = cliente_id
        else:
            assert proveedor_id is not None
            remitente_id = proveedor_id

        # Solo mensajes TEXT del cliente desbloquean al proveedor
        if remitente_tipo == "CLIENTE" and not conv.iniciada_por_cliente and tipo_contenido == "TEXT":
            marcar_conversacion_iniciada(db, conv)

        # La imagen llega en base64 dentro del JSON pero se guarda en
        # binario: acá es donde deja de ser texto.
        imagen, imagen_mime = (
            desde_base64(imagen_base64) if imagen_base64 else (None, None)
        )

        msg = create_mensaje(
            db=db,
            conversacion_id=conversacion_id,
            remitente_tipo=remitente_tipo,
            remitente_id=remitente_id,
            contenido=contenido,
            tipo_contenido=tipo_contenido,
            imagen=imagen,
            imagen_mime=imagen_mime,
        )
        touch_conversacion(db, conversacion_id)

        if remitente_tipo == "CLIENTE":
            dest_usuario_id = conv.proveedor.usuario_id
            sender_name = self._get_nombre_cliente(conv)
        else:
            dest_usuario_id = conv.cliente.usuario_id
            sender_name = self._get_nombre_proveedor(conv)

        solicitud_titulo = (
            conv.oferta.solicitud.titulo
            if conv.oferta and conv.oferta.solicitud
            else None
        )

        await self._deliver_message(
            db=db,
            msg=msg,
            conversacion_id=conversacion_id,
            dest_usuario_id=dest_usuario_id,
            sender_name=sender_name,
            remitente_tipo=remitente_tipo,
            solicitud_titulo=solicitud_titulo,
        )
        return msg

    async def _deliver_message(
        self,
        db: Session,
        msg: Mensaje,
        conversacion_id: int,
        dest_usuario_id: int,
        sender_name: str,
        remitente_tipo: str,
        solicitud_titulo: str | None = None,
    ) -> None:
        """
        Intenta WS primero. Si no hay conexión, usa FCM.
        Si el destinatario tiene WS pero está en OTRO chat → evento de notificación.

        La notificación persistente (`save_safe`, alimenta la campana y el
        historial) se guarda siempre que el destinatario NO esté viendo esta
        conversación en vivo — sea que el mensaje se haya entregado por WS
        (`chat_notification`) o por FCM. Antes solo se guardaba en la rama de
        FCM, así que un destinatario con WS conectado (que es el caso normal
        con la app abierta, aunque esté en otra pantalla) nunca generaba nada
        en su campana ni quedaba en su historial de notificaciones.
        """
        preview = "📷 Imagen" if msg.tipo_contenido == "IMAGE" else (msg.contenido or "")[:80]

        ws_payload_message = {
            "type": "new_message",
            "conversacion_id": conversacion_id,
            "mensaje": _serialize_mensaje(msg),
        }
        ws_payload_notify = {
            "type": "chat_notification",
            "conversacion_id": conversacion_id,
            "preview": preview,
            "sender_name": sender_name,
            "solicitud_titulo": solicitud_titulo,
            # Permite al frontend actualizar ultimo_mensaje/updated_at y
            # reordenar la lista de conversaciones sin un refetch REST.
            "mensaje": _serialize_mensaje(msg),
        }

        if manager.has_connection(dest_usuario_id):
            if manager.is_watching_chat(dest_usuario_id, conversacion_id):
                if await manager.send_to_user(dest_usuario_id, ws_payload_message):
                    return  # viéndolo en vivo — no hace falta notificación
            else:
                if await manager.send_to_user(dest_usuario_id, ws_payload_notify):
                    self._persist_chat_notification(
                        dest_usuario_id, conversacion_id, sender_name,
                        solicitud_titulo, preview,
                    )
                    return
            # WS falló (conexión caída sin que el manager lo detectara) → caer a FCM
            logger.warning(
                "ws_delivery_failed_fallback_fcm user_id=%s conv=%s",
                dest_usuario_id, conversacion_id,
            )

        # Sin WS (o WS falló arriba) → push FCM (data-only, igual que llamadas).
        fcm_sender = (
            f"{sender_name} · {solicitud_titulo}"
            if solicitud_titulo
            else sender_name
        )
        fcm_data = {
            "type": "CHAT_MESSAGE",
            "conversacion_id": str(conversacion_id),
            "sender_name": fcm_sender,
            "preview": preview,
            "screen": "ChatScreen",
            # Datos mínimos del mensaje para que el resync al volver a
            # foreground pueda reflejar ultimo_mensaje/updated_at sin
            # esperar el refetch REST completo de la lista.
            "mensaje_id": str(msg.id),
            "tipo_contenido": msg.tipo_contenido,
            "enviado_at": msg.enviado_at.isoformat() if msg.enviado_at else "",
        }
        event_bus.publish(NotificationDispatchEvent(
            method="send_data_only_to_users",
            args=(dest_usuario_id, fcm_data),
            needs_background_tasks=False,
        ))

        self._persist_chat_notification(
            dest_usuario_id, conversacion_id, sender_name, solicitud_titulo, preview,
        )

    def _persist_chat_notification(
        self,
        dest_usuario_id: int,
        conversacion_id: int,
        sender_name: str,
        solicitud_titulo: str | None,
        preview: str,
    ) -> None:
        """Guarda la fila de notificación (campana + historial) — no bloquea el flujo."""
        notif_title = (
            f"{sender_name} · {solicitud_titulo}"
            if solicitud_titulo
            else f"Nuevo mensaje de {sender_name}"
        )
        NotificacionService().save_safe(
            usuario_id=dest_usuario_id,
            title=notif_title,
            body=preview,
            notif_type="CHAT_MESSAGE",
            data={
                "type": "CHAT_MESSAGE",
                "conversacion_id": str(conversacion_id),
                "screen": "ChatScreen",
            },
            target_route=f"/chat/{conversacion_id}",
        )

    # ── Listar conversaciones ────────────────────────────────────────────────

    def list_for_cliente(
        self,
        db: Session,
        cliente_id: int,
        page: int = 1,
        limit: int = 20,
    ) -> dict:
        items, total, total_pages = get_conversaciones_by_cliente(db, cliente_id, page, limit)
        unread_total = count_total_no_leidos_cliente(db, cliente_id)
        return {
            "items": items,
            "total": total,
            "page": page,
            "limit": limit,
            "total_pages": total_pages,
            "unread_total": unread_total,
        }

    def list_for_proveedor(
        self,
        db: Session,
        proveedor_id: int,
        page: int = 1,
        limit: int = 20,
    ) -> dict:
        items, total, total_pages = get_conversaciones_by_proveedor(db, proveedor_id, page, limit)
        unread_total = count_total_no_leidos_proveedor(db, proveedor_id)
        return {
            "items": items,
            "total": total,
            "page": page,
            "limit": limit,
            "total_pages": total_pages,
            "unread_total": unread_total,
        }

    # ── Historial de mensajes ─────────────────────────────────────────────────

    def get_mensajes(
        self,
        db: Session,
        conversacion_id: int,
        cliente_id: int | None,
        proveedor_id: int | None,
        page: int = 1,
        limit: int = 50,
    ) -> dict:
        conv, role = self.get_conversacion_for_user(
            db, conversacion_id, cliente_id, proveedor_id
        )
        items, total, total_pages = get_mensajes_paginados(db, conversacion_id, page, limit)
        return {
            "items": items,
            "total": total,
            "page": page,
            "limit": limit,
            "total_pages": total_pages,
            "conversacion": conv,
            "mi_rol": role,
        }

    def get_mensaje_imagen(
        self,
        db: Session,
        mensaje_id: int,
        cliente_id: int | None,
        proveedor_id: int | None,
    ) -> tuple[bytes, str]:
        """Bytes de la imagen de un mensaje, para quien participa del chat.

        Autoriza por la conversación del mensaje, igual que el historial: si
        el usuario no puede leer la conversación tampoco puede ver sus fotos.
        """
        msg = get_mensaje_by_id(db, mensaje_id)
        if msg is None or msg.imagen is None:
            raise HTTPException(status_code=404, detail="Imagen no encontrada")

        self.get_conversacion_for_user(
            db, msg.conversacion_id, cliente_id, proveedor_id
        )
        return msg.imagen, msg.imagen_mime or "image/jpeg"

    # ── Marcar leídos ─────────────────────────────────────────────────────────

    def mark_read(
        self,
        db: Session,
        conversacion_id: int,
        cliente_id: int | None,
        proveedor_id: int | None,
    ) -> int:
        _, role = self.get_conversacion_for_user(
            db, conversacion_id, cliente_id, proveedor_id
        )
        return marcar_mensajes_leidos(db, conversacion_id, role)

    # ── Bloqueo de conversaciones (hook desde request_service) ───────────────

    def bloquear_por_aceptacion(
        self,
        db: Session,
        solicitud_id: int,
        oferta_aceptada_id: int,
        cliente_id: int,
        proveedor_id: int,
    ) -> int:
        """
        Llamar cuando el cliente acepta una oferta.
        1. Bloquea todas las conversaciones competidoras de la solicitud.
        2. Garantiza que la conversación de la oferta aceptada existe y está habilitada
           para ambos lados (crea la conversación si aún no existía).
        """
        count = bloquear_conversaciones_por_solicitud(
            db, solicitud_id, oferta_aceptada_id
        )
        marcar_chat_aceptado(db, oferta_aceptada_id, cliente_id, proveedor_id)
        logger.info(
            "chat_bloqueo_por_aceptacion solicitud_id=%s oferta_aceptada=%s bloqueadas=%s",
            solicitud_id, oferta_aceptada_id, count,
        )
        return count

    def bloquear_expirados_post_aceptacion(self, db: Session) -> int:
        """
        Bloquea chats ACTIVOS cuya oferta fue aceptada hace más del umbral configurado.
        Si `chat_post_aceptacion_minutos_test` está definido en config, lo usa como override
        para facilitar pruebas con ventanas de tiempo cortas.
        """
        from tdservice.app.core.config import DB_CONFIG
        return bloquear_chats_post_aceptacion_expirados(
            db,
            dias=DB_CONFIG.chat_post_aceptacion_dias,
            minutos_override=DB_CONFIG.chat_post_aceptacion_minutos_test,
        )

    def bloquear_por_cierre(self, db: Session, solicitud_id: int) -> int:
        """
        Llamar cuando el cliente cierra una solicitud sin aceptar oferta.
        Bloquea TODAS las conversaciones de la solicitud.
        """
        count = bloquear_todas_conversaciones_solicitud(db, solicitud_id)
        logger.info(
            "chat_bloqueo_por_cierre solicitud_id=%s bloqueadas=%s",
            solicitud_id, count,
        )
        return count

    # ── Mensajes de evento (actualización de oferta/solicitud) ───────────────

    async def notify_oferta_actualizada(self, oferta_id: int, proveedor_id: int) -> None:
        """
        Crea un mensaje tipo EVENT en la conversación de la oferta actualizada
        y lo entrega por WS a ambos participantes.
        Crea su propia sesión de DB para no depender de la sesión del endpoint (que ya fue cerrada).
        """
        import json as _json

        from tdservice.app.core.database import SessionLocal
        db = SessionLocal()
        try:
            conv = get_conversacion_by_oferta_id(db, oferta_id)
            if not conv:
                return
            msg = create_mensaje(
                db=db,
                conversacion_id=conv.id,
                remitente_tipo="PROVEEDOR",
                remitente_id=proveedor_id,
                contenido=_json.dumps(
                    {"event": "oferta_actualizada"}, ensure_ascii=False
                ),
                tipo_contenido="EVENT",
            )
            payload = {
                "type": "new_message",
                "conversacion_id": conv.id,
                "mensaje": _serialize_mensaje(msg),
            }
            for uid in (conv.cliente.usuario_id, conv.proveedor.usuario_id):
                await manager.send_to_user(uid, payload)
        except Exception as exc:
            logger.warning("notify_oferta_actualizada oferta_id=%s error=%s", oferta_id, exc)
        finally:
            db.close()

    async def notify_solicitud_actualizada(self, solicitud_id: int, cliente_id: int) -> None:
        """
        Crea mensajes tipo EVENT en todas las conversaciones activas de la
        solicitud y los entrega por WS.
        Crea su propia sesión de DB para no depender de la sesión del endpoint (que ya fue cerrada).
        """
        import json as _json

        from tdservice.app.core.database import SessionLocal
        db = SessionLocal()
        try:
            convs = get_conversaciones_by_solicitud_id(db, solicitud_id)
            for conv in convs:
                if conv.esta_bloqueada:
                    continue
                msg = create_mensaje(
                    db=db,
                    conversacion_id=conv.id,
                    remitente_tipo="CLIENTE",
                    remitente_id=cliente_id,
                    contenido=_json.dumps(
                        {"event": "solicitud_actualizada"}, ensure_ascii=False
                    ),
                    tipo_contenido="EVENT",
                )
                payload = {
                    "type": "new_message",
                    "conversacion_id": conv.id,
                    "mensaje": _serialize_mensaje(msg),
                }
                for uid in (conv.cliente.usuario_id, conv.proveedor.usuario_id):
                    await manager.send_to_user(uid, payload)
        except Exception as exc:
            logger.warning(
                "notify_solicitud_actualizada sol_id=%s error=%s", solicitud_id, exc
            )
        finally:
            db.close()

    # ── Helpers de nombres ────────────────────────────────────────────────────

    def _get_nombre_cliente(self, conv: Conversacion) -> str:
        c = conv.cliente
        partes = []
        if getattr(c, "primer_nombre", None):
            partes.append(c.primer_nombre)
        if getattr(c, "apellido_paterno", None):
            partes.append(c.apellido_paterno)
        return " ".join(partes) if partes else f"Cliente #{conv.cliente_id}"

    def _get_nombre_proveedor(self, conv: Conversacion) -> str:
        p = conv.proveedor
        nombre = getattr(p, "nombre_comercial", None) or getattr(p, "razon_social", None)
        return nombre or f"Proveedor #{conv.proveedor_id}"


# ─────────────────────────────────────────────────────────────────────────────
# Serialización de mensajes (usado por WS y REST)
# ─────────────────────────────────────────────────────────────────────────────

def _serialize_mensaje(msg: Mensaje) -> dict:
    """El mensaje ya no lleva la imagen: `tipo_contenido == "IMAGE"` le dice al
    cliente que la pida en GET /chat/mensajes/{id}/imagen.

    Antes existía una variante "light" que la omitía en los listados, porque
    incrustarla hacía que abrir un chat con veinte fotos bajara las veinte.
    Ahora ninguna la lleva y las dos versiones eran la misma.
    """
    return {
        "id": msg.id,
        "conversacion_id": msg.conversacion_id,
        "remitente_tipo": msg.remitente_tipo,
        "remitente_id": msg.remitente_id,
        "contenido": msg.contenido,
        "tipo_contenido": msg.tipo_contenido,
        "enviado_at": msg.enviado_at.isoformat() if msg.enviado_at else None,
        "leido_at": msg.leido_at.isoformat() if msg.leido_at else None,
    }


def _serialize_conversacion(conv: Conversacion, mi_rol: str, unread_count: int) -> dict:
    # Último mensaje (el más reciente, si ya se cargaron)
    ultimo = conv.mensajes[-1] if conv.mensajes else None
    oferta = conv.oferta

    proveedor_nombre = ChatService()._get_nombre_proveedor(conv)
    cliente_nombre = ChatService()._get_nombre_cliente(conv)
    oferta_total = None
    if oferta:
        amount = oferta.total_final if oferta.total_final is not None else oferta.total
        oferta_total = float(amount) if amount is not None else None

    return {
        "id": conv.id,
        "oferta_id": conv.oferta_id,
        "cliente_id": conv.cliente_id,
        "proveedor_id": conv.proveedor_id,
        "estado": conv.estado,
        "iniciada_por_cliente": conv.iniciada_por_cliente,
        "mi_rol": mi_rol,
        "proveedor_nombre": proveedor_nombre,
        "cliente_nombre": cliente_nombre,
        "proveedor_usuario_id": conv.proveedor.usuario_id if conv.proveedor else None,
        "oferta_descripcion": oferta.descripcion if oferta and oferta.descripcion else None,
        "oferta_total": oferta_total,
        "solicitud_id": oferta.solicitud_id if oferta else None,
        "solicitud_titulo": oferta.solicitud.titulo if oferta and oferta.solicitud else None,
        "solicitud_imagen_id": str(oferta.solicitud.imagen_id) if oferta and oferta.solicitud and oferta.solicitud.imagen_id else None,
        "unread_count": unread_count,
        "ultimo_mensaje": _serialize_mensaje(ultimo) if ultimo else None,
        "created_at": conv.created_at.isoformat() if conv.created_at else None,
        "updated_at": conv.updated_at.isoformat() if conv.updated_at else None,
    }


def get_chat_service() -> IChatService:
    return ChatService()
