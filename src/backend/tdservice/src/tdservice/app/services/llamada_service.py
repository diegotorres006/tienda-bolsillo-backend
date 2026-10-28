"""
LlamadaService: lógica de negocio completa para llamadas 1 a 1.

Seguridad de tokens Agora:
  - El token NUNCA viaja en el payload FCM.
  - Se genera solo en backend, bajo demanda, al aceptar la llamada.
  - El App Certificate permanece exclusivamente en servidor.
  - Cada token está vinculado a (canal, uid, expiración).

Anti race-condition:
  - Aceptar usa UPDATE ... WHERE estado='ringing' RETURNING id.
  - Si 0 filas → otro dispositivo ya aceptó → 409 Conflict.
  - Transacción atómica: no hay ventana para doble aceptación.
"""

import asyncio
import json as _json
import logging
import time
import uuid
from datetime import datetime, timedelta

from agora_token_builder import RtcTokenBuilder
from fastapi import HTTPException, status
from sqlalchemy import and_, func, text, update
from sqlalchemy.orm import Session

from tdservice.app.core.config import DB_CONFIG
from tdservice.app.core.database import SessionLocal
from tdservice.app.core.events import NotificationDispatchEvent, event_bus
from tdservice.app.core.exceptions import BussinesException
from tdservice.app.models.Cliente import Cliente
from tdservice.app.models.CuentaDispositivo import CuentaDispositivo
from tdservice.app.models.Dispositivo import Dispositivo
from tdservice.app.models.DispositivoUsuario import (
    DispositivoUsuario,
)
from tdservice.app.models.Llamada import ESTADOS_ACTIVOS, EstadoLlamada, Llamada
from tdservice.app.models.Proveedor import Proveedor
from tdservice.app.repository.chat_repository import (
    create_mensaje as create_chat_mensaje,
)
from tdservice.app.repository.chat_repository import (
    get_conversacion_by_id,
    has_conversacion_between,
    update_call_mensaje,
)
from tdservice.app.services.call_ws_service import (
    CALL_WS_GRACE_SECONDS,
    call_manager,
)
from tdservice.app.services.interfaces.llamada_service import ILlamadaService
from tdservice.app.services.notificacion_service import NotificacionService

logger = logging.getLogger(__name__)

CALL_TIMEOUT_SECONDS = 30

# Red de seguridad: si una llamada lleva más de esto en un estado activo sin
# que ningún mecanismo normal (timeout_watcher, grace period del WS) la haya
# cerrado, se asume huérfana (p. ej. el WS de señalización nunca llegó a
# conectar) y se fuerza su cierre — ver sweep_orphaned_calls.
ORPHANED_CALL_STALE_MINUTES = 20


async def ws_notify_call_message(
    db: Session,
    chat_mensaje_id: int,
    conversacion_id: int,
    is_new: bool = False,
) -> None:
    """
    Entrega el mensaje CALL por WS a los dos participantes del chat.
    is_new=True → evento 'new_message' (creación).
    is_new=False → evento 'call_message_updated' (resultado final).
    """
    # Importes locales para evitar circularidad en tiempo de carga
    from tdservice.app.models.Chat import Conversacion as ConvModel
    from tdservice.app.models.Chat import Mensaje as MensajeModel
    from tdservice.app.services.chat_service import (
        _serialize_mensaje,
    )
    from tdservice.app.services.chat_service import (
        manager as ws_manager,
    )

    try:
        msg = db.query(MensajeModel).filter(MensajeModel.id == chat_mensaje_id).first()
        conv = db.query(ConvModel).filter(ConvModel.id == conversacion_id).first()
        if not msg or not conv:
            return

        payload = {
            "type": "new_message" if is_new else "call_message_updated",
            "conversacion_id": conversacion_id,
            "mensaje": _serialize_mensaje(msg),
        }

        for uid in (conv.cliente.usuario_id, conv.proveedor.usuario_id):
            await ws_manager.send_to_user(uid, payload)
    except Exception as exc:
        logger.warning(
            "ws_notify_call_message_failed conv_id=%s error=%s",
            conversacion_id, exc,
        )
TOKEN_DURATION_SECONDS = 7200  # 2 horas — si la llamada dura más, Agora notifica


# ---------------------------------------------------------------------------
# Helpers privados
# ---------------------------------------------------------------------------

def _agora_token(channel: str, uid: int) -> str:
    """
    Genera un token RTC de Agora.
    NUNCA llamar desde un endpoint que no valide autorización previamente.
    El App Certificate es secreto de servidor.
    """
    # Sin credenciales, RtcTokenBuilder falla con un AttributeError sobre
    # None que acaba en el catch-all como "Error interno del servidor" —
    # ilegible para diagnosticar una config faltante (agora.appID/
    # appCertificate vienen solo de config.json, ver core/config.py).
    if not DB_CONFIG.agora.appID or not DB_CONFIG.agora.appCertificate:
        raise BussinesException(
            detail=(
                "El servicio de videollamadas no está configurado en el "
                "servidor. Contacta al administrador."
            ),
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        )

    expire_ts = int(time.time()) + TOKEN_DURATION_SECONDS
    return RtcTokenBuilder.buildTokenWithUid(
        DB_CONFIG.agora.appID,
        DB_CONFIG.agora.appCertificate,
        channel,
        uid,
        1,  # RtcRole.PUBLISHER
        expire_ts,
    )


def _fcm_send(devices: list[Dispositivo], title: str, body: str, data: dict) -> None:
    """Envía FCM a cada dispositivo -- delega en
    NotificationService.send_call_signal_to_devices (ver ese método para
    el detalle de por qué la señalización de llamadas no pasa por el
    filtro de cuenta activa)."""
    event_bus.publish(NotificationDispatchEvent(
        method="send_call_signal_to_devices",
        args=(devices, title, body, data),
        needs_background_tasks=False,
    ))


def _devices_de_usuario(db: Session, usuario_id: int) -> list[Dispositivo]:
    """Todos los dispositivos con cuenta guardada de este usuario -- a
    propósito SIN filtrar por CuentaDispositivo.activo (TICKET-13): una
    llamada entrante debe sonar en cualquier cuenta guardada en el
    dispositivo, esté o no activa en este momento. Reemplaza la lectura
    directa de la tabla legacy dispositivos_usuario para decidir "a
    quién llamar" -- el bookkeeping de "quién contestó"
    (Llamada.dispositivo_respondio_id) sigue resolviéndose contra esa
    tabla por separado, sin cambios."""
    return (
        db.query(Dispositivo)
        .join(CuentaDispositivo, CuentaDispositivo.device_id == Dispositivo.device_id)
        .filter(
            CuentaDispositivo.usuario_id == usuario_id,
            Dispositivo.fcm_token_actual.isnot(None),
        )
        .distinct()
        .all()
    )


def _get_proveedor_devices(db: Session, proveedor_usuario_id: int) -> list[Dispositivo]:
    return _devices_de_usuario(db, proveedor_usuario_id)


def _get_user_devices(db: Session, usuario_id: int) -> list[Dispositivo]:
    return _devices_de_usuario(db, usuario_id)


def _caller_name(cliente: Cliente) -> str:
    name = (cliente.primer_nombre or "").strip()
    return name if name else "Cliente"


# ---------------------------------------------------------------------------
# Servicio principal
# ---------------------------------------------------------------------------

class LlamadaService(ILlamadaService):

    # ------------------------------------------------------------------
    # Iniciar llamada (solo CLIENTE)
    # ------------------------------------------------------------------
    def initiate_call(
        self,
        db: Session,
        cliente: Cliente,
        proveedor_usuario_id: int,
        conversacion_id: int | None = None,
    ) -> Llamada:
        """
        Crea la entidad Call, envía FCM a todos los dispositivos del proveedor
        y retorna el objeto Llamada con call_id.
        """
        proveedor = (
            db.query(Proveedor)
            .filter(Proveedor.usuario_id == proveedor_usuario_id)
            .first()
        )
        if not proveedor:
            raise HTTPException(status_code=404, detail="Proveedor no encontrado")

        # Solo se puede llamar a un proveedor con el que hubo contacto
        # comercial previo (conversación nacida de una oferta real) — evita
        # que cualquier usuario autenticado pueda llamar a cualquier
        # proveedor del sistema sin relación alguna.
        if not has_conversacion_between(db, cliente.id, proveedor.id):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="No tienes una conversación previa con este proveedor",
            )

        # Locks de transacción (se liberan solos al hacer commit/rollback) para
        # cerrar la ventana de carrera entre el chequeo de "sin llamada activa"
        # y el INSERT, evitando dos llamadas activas simultáneas para el mismo
        # cliente o proveedor.
        db.execute(text("SELECT pg_advisory_xact_lock(1, :id)"), {"id": cliente.id})
        db.execute(text("SELECT pg_advisory_xact_lock(2, :id)"), {"id": proveedor.id})

        if (
            db.query(Llamada)
            .filter(
                Llamada.cliente_id == cliente.id,
                Llamada.estado.in_(list(ESTADOS_ACTIVOS)),
            )
            .first()
        ):
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Ya tienes una llamada activa",
            )

        if (
            db.query(Llamada)
            .filter(
                Llamada.proveedor_id == proveedor.id,
                Llamada.estado.in_(list(ESTADOS_ACTIVOS)),
            )
            .first()
        ):
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="El proveedor está ocupado en este momento",
            )

        devices = _get_proveedor_devices(db, proveedor_usuario_id)
        if not devices:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Este proveedor no está disponible para llamadas en este momento. Intenta contactarlo por chat.",
            )

        llamada = Llamada(
            cliente_id=cliente.id,
            proveedor_id=proveedor.id,
            estado=EstadoLlamada.CALLING,
            iniciada_at=datetime.now(),
        )
        db.add(llamada)
        db.flush()  # genera call_id (UUID por defecto en Python)

        call_id_str = str(llamada.call_id)
        nombre = _caller_name(cliente)

        # 5. Enviar FCM a cada dispositivo — incluye dispositivo_id como dato
        #    (server-originated, seguro para uso en accept_call). El
        #    contrato con la app sigue siendo el id legacy (int) de
        #    dispositivos_usuario -- accept_call no cambió (TICKET-13 solo
        #    migró la resolución de "a quién llamar", no ese round-trip),
        #    así que se resuelve por token para no romper la app instalada.
        legacy_por_token = {
            d.fcm_token: d.id
            for d in db.query(DispositivoUsuario).filter(
                DispositivoUsuario.usuario_id == proveedor_usuario_id
            )
        }
        for device in devices:
            legacy_id = legacy_por_token.get(device.fcm_token_actual)
            if legacy_id is None:
                logger.warning(
                    "initiate_call: dispositivo %s sin fila legacy en "
                    "dispositivos_usuario -- se omite (accept_call todavía "
                    "depende de ese id), proveedor_usuario_id=%s",
                    device.device_id, proveedor_usuario_id,
                )
                continue
            _fcm_send(
                devices=[device],
                title="Llamada entrante",
                body=f"{nombre} te está llamando",
                data={
                    "type": "incoming_call",
                    "call_id": call_id_str,
                    "caller_name": nombre,
                    "dispositivo_id": str(legacy_id),
                    "usuario_id": str(proveedor_usuario_id),
                    "target_route": f"/incoming_call?call_id={call_id_str}",
                },
            )

        llamada.estado = EstadoLlamada.RINGING
        llamada.timbrado_at = datetime.now()
        db.commit()
        db.refresh(llamada)

        if conversacion_id is not None:
            conv = get_conversacion_by_id(db, conversacion_id)
            if conv and conv.cliente_id == llamada.cliente_id:
                try:
                    call_msg = create_chat_mensaje(
                        db=db,
                        conversacion_id=conversacion_id,
                        remitente_tipo="CLIENTE",
                        remitente_id=llamada.cliente_id,
                        contenido=_json.dumps({"estado": "en_curso"}),
                        tipo_contenido="CALL",
                    )
                    # create_chat_mensaje ya hizo commit; ahora vinculamos y marcamos iniciada
                    from sqlalchemy import text as _text
                    db.execute(
                        _text(
                            "UPDATE conversaciones SET iniciada_por_cliente = TRUE,"
                            " updated_at = NOW() WHERE id = :cid"
                        ),
                        {"cid": conversacion_id},
                    )
                    db.execute(
                        update(Llamada)
                        .where(Llamada.id == llamada.id)
                        .values(
                            conversacion_id=conversacion_id,
                            chat_mensaje_id=call_msg.id,
                        )
                        .execution_options(synchronize_session=False)
                    )
                    db.commit()
                    llamada.conversacion_id = conversacion_id
                    llamada.chat_mensaje_id = call_msg.id
                except Exception as exc:
                    logger.warning(
                        "chat_call_message_failed conv_id=%s error=%s",
                        conversacion_id, exc,
                    )
                    db.rollback()

        # Guardar notificación para el proveedor (best-effort, sesión propia)
        notif_data: dict = {"call_id": call_id_str}
        if conversacion_id is not None:
            notif_data["conversacion_id"] = str(conversacion_id)
        NotificacionService().save_safe(
            usuario_id=proveedor_usuario_id,
            title="Llamada entrante",
            body=f"{nombre} te está llamando",
            notif_type="CALL_INCOMING",
            data=notif_data,
            target_route=f"/incoming_call?call_id={call_id_str}",
        )

        logger.info(
            "call_initiated call_id=%s cliente_id=%s proveedor_id=%s devices=%d",
            call_id_str, cliente.id, proveedor.id, len(devices),
        )
        return llamada

    # ------------------------------------------------------------------
    # Aceptar llamada (solo PROVEEDOR) — atomico, anti race-condition
    # ------------------------------------------------------------------
    def accept_call(
        self,
        db: Session,
        proveedor: Proveedor,
        call_id: str,
        dispositivo_id: int,
    ) -> dict:
        """
        Actualiza estado a CONNECTING de forma atómica (WHERE estado=ringing).
        Genera token Agora SOLO en este momento — nunca antes ni en FCM.
        Retorna {channel, token, app_id, uid} para el dispositivo aceptante.
        """
        # Buscar el dispositivo que envió el push (solo para bookkeeping: qué
        # dispositivo respondió y a cuáles otros avisar que cierren pantalla).
        # La identidad del proveedor YA está autenticada por el JWT (get_provider);
        # esta fila puede haber sido reemplazada entre el "ring" y el "accept"
        # (rotación de token FCM o eviction FIFO por MAX_DEVICES_PER_USER), así
        # que su ausencia no debe bloquear la aceptación de una llamada legítima.
        device = (
            db.query(DispositivoUsuario)
            .filter(
                DispositivoUsuario.id == dispositivo_id,
                DispositivoUsuario.usuario_id == proveedor.usuario_id,
            )
            .first()
        )
        if not device:
            logger.warning(
                "call_accept_device_stale call_id=%s proveedor_id=%s dispositivo_id=%s",
                call_id, proveedor.id, dispositivo_id,
            )
        dispositivo_respondio_id = device.id if device else None

        # Canal derivado del call_id (único por llamada)
        canal = f"tb_{call_id.replace('-', '')}"

        # UPDATE atómico: solo se ejecuta si estado=ringing
        result = db.execute(
            update(Llamada)
            .where(
                and_(
                    Llamada.call_id == uuid.UUID(call_id),
                    Llamada.proveedor_id == proveedor.id,
                    Llamada.estado == EstadoLlamada.RINGING,
                )
            )
            .values(
                estado=EstadoLlamada.CONNECTING,
                dispositivo_respondio_id=dispositivo_respondio_id,
                aceptada_at=datetime.now(),
                canal_agora=canal,
            )
            .returning(Llamada.id, Llamada.cliente_id)
            .execution_options(synchronize_session=False)
        )
        row = result.fetchone()
        if not row:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Llamada no disponible: ya fue aceptada, rechazada o expiró",
            )

        _, cliente_id = row

        # Generar token ANTES de confirmar el paso a CONNECTING: si falla
        # (credenciales de Agora ausentes/inválidas), el rollback deja la
        # llamada en RINGING y el proveedor puede reintentar. Commiteando
        # primero, un fallo acá la dejaba huérfana en CONNECTING — sin poder
        # reintentar (el UPDATE atómico exige RINGING → 409) hasta que
        # expirara por ORPHANED_CALL_STALE_MINUTES.
        try:
            token_proveedor = _agora_token(canal, proveedor.usuario_id)
        except Exception:
            db.rollback()
            raise

        db.commit()

        logger.info(
            "call_accepted call_id=%s proveedor_id=%s device_id=%s",
            call_id, proveedor.id, dispositivo_respondio_id,
        )

        # Notificar a los otros dispositivos del proveedor: cerrar pantalla.
        # Misma fuente que initiate_call (Dispositivo/CuentaDispositivo, sin
        # filtrar por activo) -- se excluye el que contestó por token, ya
        # que `device`/`dispositivo_respondio_id` siguen resueltos contra
        # la tabla legacy (ver comentario en initiate_call).
        otros_query = (
            db.query(Dispositivo)
            .join(CuentaDispositivo, CuentaDispositivo.device_id == Dispositivo.device_id)
            .filter(
                CuentaDispositivo.usuario_id == proveedor.usuario_id,
                Dispositivo.fcm_token_actual.isnot(None),
            )
        )
        if device is not None and device.fcm_token:
            otros_query = otros_query.filter(
                Dispositivo.fcm_token_actual != device.fcm_token
            )
        otros = otros_query.distinct().all()
        if otros:
            _fcm_send(
                devices=otros,
                title="Llamada contestada",
                body="La llamada fue aceptada en otro dispositivo",
                data={"type": "call_accepted_elsewhere", "call_id": call_id},
            )

        # Notificar al cliente: puede obtener su token
        cliente_obj = db.query(Cliente).filter(Cliente.id == cliente_id).first()
        if cliente_obj:
            _fcm_send(
                devices=_get_user_devices(db, cliente_obj.usuario_id),
                title="call_accepted",
                body="Tu llamada fue aceptada",
                data={"type": "call_accepted", "call_id": call_id},
            )
            NotificacionService().save_safe(
                usuario_id=cliente_obj.usuario_id,
                title="Llamada aceptada",
                body="Tu llamada fue aceptada",
                notif_type="CALL_ACCEPTED",
                data={"call_id": call_id},
                target_route="/calls",
            )

        return {
            "channel": canal,
            "token": token_proveedor,
            "app_id": DB_CONFIG.agora.appID,
            "uid": proveedor.usuario_id,
            "cliente_usuario_id": cliente_obj.usuario_id if cliente_obj else None,
        }

    # ------------------------------------------------------------------
    # Obtener token del CLIENTE (después de que proveedor aceptó)
    # ------------------------------------------------------------------
    def get_client_token(self, db: Session, cliente: Cliente, call_id: str) -> dict:
        """
        Genera y retorna el token Agora para el cliente.
        Solo válido si la llamada está en CONNECTING o ACTIVE.
        """
        try:
            call_uuid = uuid.UUID(call_id)
        except ValueError:
            raise HTTPException(status_code=400, detail="call_id inválido")

        llamada = (
            db.query(Llamada)
            .filter(
                Llamada.call_id == call_uuid,
                Llamada.cliente_id == cliente.id,
                Llamada.estado.in_([EstadoLlamada.CONNECTING, EstadoLlamada.ACTIVE]),
            )
            .first()
        )
        if not llamada or not llamada.canal_agora:
            raise HTTPException(
                status_code=404,
                detail="Llamada no encontrada o aún no aceptada",
            )

        token = _agora_token(llamada.canal_agora, cliente.usuario_id)

        # Primera vez que el cliente obtiene el token → marcar ACTIVE
        if llamada.estado == EstadoLlamada.CONNECTING:
            llamada.estado = EstadoLlamada.ACTIVE
            db.commit()

        logger.info("client_token_issued call_id=%s cliente_id=%s", call_id, cliente.id)
        return {
            "channel": llamada.canal_agora,
            "token": token,
            "app_id": DB_CONFIG.agora.appID,
            "uid": cliente.usuario_id,
        }

    # ------------------------------------------------------------------
    # Rechazar llamada
    # ------------------------------------------------------------------
    def reject_call(
        self,
        db: Session, proveedor: Proveedor, call_id: str
    ) -> tuple[int, int] | None:
        """Retorna (chat_mensaje_id, conversacion_id) si hay chat vinculado, o None."""
        try:
            call_uuid = uuid.UUID(call_id)
        except ValueError:
            raise HTTPException(status_code=400, detail="call_id inválido")

        result = db.execute(
            update(Llamada)
            .where(
                and_(
                    Llamada.call_id == call_uuid,
                    Llamada.proveedor_id == proveedor.id,
                    Llamada.estado == EstadoLlamada.RINGING,
                )
            )
            .values(
                estado=EstadoLlamada.REJECTED,
                finalizada_at=datetime.now(),
                razon_fin="rejected",
            )
            .returning(Llamada.cliente_id, Llamada.chat_mensaje_id, Llamada.conversacion_id)
            .execution_options(synchronize_session=False)
        )
        row = result.fetchone()
        if not row:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="No se puede rechazar: la llamada no está en estado ringing",
            )
        db.commit()
        cliente_id_val, chat_mensaje_id, conv_id = row

        if chat_mensaje_id:
            try:
                update_call_mensaje(db, chat_mensaje_id, {"estado": "rechazada"})
            except Exception as exc:
                logger.warning("chat_call_update_failed mensaje_id=%s error=%s", chat_mensaje_id, exc)

        cliente_obj = db.query(Cliente).filter(Cliente.id == cliente_id_val).first()
        if cliente_obj:
            _fcm_send(
                devices=_get_user_devices(db, cliente_obj.usuario_id),
                title="Llamada rechazada",
                body="Tu llamada no fue contestada",
                data={"type": "call_rejected", "call_id": call_id},
            )
            notif_data_rejected: dict = {"call_id": call_id}
            if conv_id:
                notif_data_rejected["conversacion_id"] = str(conv_id)
            NotificacionService().save_safe(
                usuario_id=cliente_obj.usuario_id,
                title="Llamada rechazada",
                body="Tu llamada no fue contestada",
                notif_type="CALL_REJECTED",
                data=notif_data_rejected,
                target_route=f"/chat/{conv_id}" if conv_id else "/chat",
            )
        logger.info("call_rejected call_id=%s proveedor_id=%s", call_id, proveedor.id)
        asyncio.create_task(call_manager.close_call(call_id, "rejected"))
        return (chat_mensaje_id, conv_id) if chat_mensaje_id and conv_id else None

    # ------------------------------------------------------------------
    # Finalizar llamada 
    # ------------------------------------------------------------------
    def end_call(
        self,
        db: Session, usuario_id: int, call_id: str
    ) -> tuple[int, int] | None:
        """Retorna (chat_mensaje_id, conversacion_id) si hay chat vinculado, o None."""
        try:
            call_uuid = uuid.UUID(call_id)
        except ValueError:
            raise HTTPException(status_code=400, detail="call_id inválido")

        terminables = [
            EstadoLlamada.RINGING,
            EstadoLlamada.CONNECTING,
            EstadoLlamada.ACTIVE,
        ]

        # cliente_id/proveedor_id son inmutables para una llamada — se puede
        # leer sin condición de carrera solo para resolver autorización,
        # antes del UPDATE atómico que sí decide si esta llamada sigue viva.
        ids_row = (
            db.query(Llamada.cliente_id, Llamada.proveedor_id)
            .filter(Llamada.call_id == call_uuid)
            .first()
        )
        if not ids_row:
            raise HTTPException(status_code=404, detail="Llamada no encontrada")
        cliente_id_val, proveedor_id_val = ids_row

        cliente_obj = db.query(Cliente).filter(Cliente.id == cliente_id_val).first()
        proveedor_obj = db.query(Proveedor).filter(Proveedor.id == proveedor_id_val).first()
        if cliente_obj is None or proveedor_obj is None:
            # No debería pasar: cliente_id/proveedor_id vienen de FKs NOT NULL
            # de la propia llamada. Si ocurre, es un problema de integridad
            # de datos real, no un caso de negocio a tolerar en silencio.
            raise HTTPException(
                status_code=500,
                detail="Cliente o proveedor de la llamada no encontrado",
            )
        if cliente_obj.usuario_id != usuario_id and proveedor_obj.usuario_id != usuario_id:
            raise HTTPException(status_code=403, detail="No autorizado para esta llamada")

        fin = datetime.now()

        # UPDATE atómico (mismo patrón anti race-condition que accept_call/
        # reject_call): si otro evento (accept/reject/timeout/otro end)
        # cambió el estado entre que el cliente decidió colgar y que esta
        # petición llegó, aquí no se sobreescribe nada — se pierde la carrera
        # con un 409 en vez de dejar la llamada en un estado inconsistente.
        result = db.execute(
            update(Llamada)
            .where(
                and_(
                    Llamada.call_id == call_uuid,
                    Llamada.estado.in_(terminables),
                )
            )
            .values(
                estado=EstadoLlamada.ENDED,
                finalizada_at=fin,
                razon_fin="ended",
            )
            .returning(Llamada.chat_mensaje_id, Llamada.conversacion_id, Llamada.aceptada_at)
            .execution_options(synchronize_session=False)
        )
        row = result.fetchone()
        if not row:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="La llamada ya no está activa (otro evento la finalizó)",
            )
        db.commit()
        chat_mensaje_id, conversacion_id_val, aceptada_at = row

        if chat_mensaje_id:
            contenido: dict = {"estado": "completada"}
            if aceptada_at:
                duracion_s = int((fin - aceptada_at).total_seconds())
                if duracion_s > 0:
                    contenido["duracion_s"] = duracion_s
            try:
                update_call_mensaje(db, chat_mensaje_id, contenido)
            except Exception as exc:
                logger.warning("chat_call_update_failed mensaje_id=%s error=%s", chat_mensaje_id, exc)

        other_uid = (
            proveedor_obj.usuario_id
            if cliente_obj.usuario_id == usuario_id
            else cliente_obj.usuario_id
        )
        _fcm_send(
            devices=_get_user_devices(db, other_uid),
            title="Llamada finalizada",
            body="La llamada ha terminado",
            data={"type": "call_ended", "call_id": call_id},
        )
        logger.info("call_ended call_id=%s by usuario_id=%s", call_id, usuario_id)
        asyncio.create_task(call_manager.close_call(call_id, "ended"))
        return (
            (chat_mensaje_id, conversacion_id_val)
            if chat_mensaje_id and conversacion_id_val
            else None
        )

    # ------------------------------------------------------------------
    # Timeout watcher (background task de FastAPI)
    # ------------------------------------------------------------------
    async def timeout_watcher(self, call_id_str: str) -> None:
        """
        Espera CALL_TIMEOUT_SECONDS. Si la llamada aún está en RINGING,
        la marca como TIMEOUT y notifica al cliente.
        Se usa SessionLocal propio para no depender del ciclo request/response.
        """
        await asyncio.sleep(CALL_TIMEOUT_SECONDS)

        db: Session = SessionLocal()
        try:
            result = db.execute(
                update(Llamada)
                .where(
                    and_(
                        Llamada.call_id == uuid.UUID(call_id_str),
                        Llamada.estado == EstadoLlamada.RINGING,
                    )
                )
                .values(
                    estado=EstadoLlamada.TIMEOUT,
                    finalizada_at=datetime.now(),
                    razon_fin="timeout",
                )
                .returning(
                    Llamada.cliente_id, Llamada.proveedor_id,
                    Llamada.chat_mensaje_id, Llamada.conversacion_id,
                )
                .execution_options(synchronize_session=False)
            )
            row = result.fetchone()
            if row:
                db.commit()
                cliente_id, proveedor_id, chat_mensaje_id, conv_id = row

                if chat_mensaje_id:
                    try:
                        update_call_mensaje(db, chat_mensaje_id, {"estado": "sin_contestar"})
                        if conv_id:
                            await ws_notify_call_message(
                                db, chat_mensaje_id, conv_id, is_new=False
                            )
                    except Exception as exc:
                        logger.warning(
                            "chat_call_update_failed mensaje_id=%s error=%s",
                            chat_mensaje_id, exc,
                        )

                notif_data_timeout: dict = {"call_id": call_id_str}
                if conv_id:
                    notif_data_timeout["conversacion_id"] = str(conv_id)
                target_chat = f"/chat/{conv_id}" if conv_id else "/chat"

                cliente_obj = db.query(Cliente).filter(Cliente.id == cliente_id).first()
                if cliente_obj:
                    _fcm_send(
                        devices=_get_user_devices(db, cliente_obj.usuario_id),
                        title="Llamada sin respuesta",
                        body="Tu llamada no fue contestada",
                        data={"type": "call_timeout", "call_id": call_id_str},
                    )
                    NotificacionService().save_safe(
                        usuario_id=cliente_obj.usuario_id,
                        title="Llamada sin respuesta",
                        body="Tu llamada no fue contestada",
                        notif_type="CALL_MISSED",
                        data=notif_data_timeout,
                        target_route=target_chat,
                    )

                proveedor_obj = db.query(Proveedor).filter(
                    Proveedor.id == proveedor_id
                ).first()
                if proveedor_obj:
                    _fcm_send(
                        devices=_get_user_devices(db, proveedor_obj.usuario_id),
                        title="Llamada perdida",
                        body="Tenías una llamada entrante que no fue contestada",
                        data={"type": "call_timeout", "call_id": call_id_str},
                    )
                    NotificacionService().save_safe(
                        usuario_id=proveedor_obj.usuario_id,
                        title="Llamada perdida",
                        body="Tenías una llamada entrante que no fue contestada",
                        notif_type="CALL_MISSED",
                        data=notif_data_timeout,
                        target_route=target_chat,
                    )

                logger.info("call_timeout call_id=%s", call_id_str)
                await call_manager.broadcast(call_id_str, {"type": "call_ended", "reason": "timeout"})
                await call_manager.close_call(call_id_str, "timeout")
        except Exception as exc:
            logger.error("timeout_watcher error call_id=%s: %s", call_id_str, exc)
            db.rollback()
        finally:
            db.close()

    # ------------------------------------------------------------------
    # Consultar estado (cliente o proveedor)
    # ------------------------------------------------------------------
    def get_status(self, db: Session, call_id: str) -> Llamada | None:
        try:
            return (
                db.query(Llamada)
                .filter(Llamada.call_id == uuid.UUID(call_id))
                .first()
            )
        except ValueError:
            return None

    # ------------------------------------------------------------------
    # Métodos de soporte para el canal WebSocket
    # ------------------------------------------------------------------

    def get_session_state(self, db: Session, call_id_str: str) -> dict:
        """
        Estado actual de la llamada para enviarlo al WS al conectar.
        Incluye elapsed_seconds si la llamada está activa (fuente de verdad del timer).
        """
        try:
            llamada = db.query(Llamada).filter(
                Llamada.call_id == uuid.UUID(call_id_str)
            ).first()
        except ValueError:
            return {}
        if not llamada:
            return {}
        elapsed = 0
        if llamada.aceptada_at and llamada.estado == EstadoLlamada.ACTIVE:
            # aceptada_at se graba con datetime.now() (hora local del servidor,
            # como todos los timestamps de Llamada) — usar la misma referencia
            # acá; mezclar con utcnow() desfasa el cronómetro por el offset de
            # zona horaria si el servidor no corre en UTC.
            elapsed = int((datetime.now() - llamada.aceptada_at).total_seconds())
        return {
            "type": "session_state",
            "call_id": call_id_str,
            "estado": llamada.estado.value,
            "elapsed_seconds": elapsed,
        }

    def get_elapsed_seconds(self, db: Session, call_id_str: str) -> int | None:
        """Segundos transcurridos desde que se aceptó la llamada, o None si no aplica."""
        try:
            llamada = db.query(Llamada).filter(
                Llamada.call_id == uuid.UUID(call_id_str)
            ).first()
        except ValueError:
            return None
        if llamada and llamada.aceptada_at and llamada.estado == EstadoLlamada.ACTIVE:
            return int((datetime.now() - llamada.aceptada_at).total_seconds())
        return None

    def renew_agora_token(self, db: Session, call_id_str: str, user_id: int) -> str | None:
        """
        Genera un nuevo token Agora para el usuario si la llamada está activa.
        Resuelve el TODO: renovar del onTokenPrivilegeWillExpire del SDK de Agora.
        """
        try:
            llamada = db.query(Llamada).filter(
                Llamada.call_id == uuid.UUID(call_id_str)
            ).first()
        except ValueError:
            return None
        if not llamada or llamada.estado != EstadoLlamada.ACTIVE or not llamada.canal_agora:
            return None
        return _agora_token(llamada.canal_agora, user_id)

    async def handle_participant_disconnect(
        self,
        call_id_str: str,
        user_id: int,
        db_factory,
    ) -> None:
        """
        Espera el grace period y auto-termina la llamada si sigue activa.
        Llamado desde el route handler como tarea asyncio al desconectarse el WS.
        La lógica de negocio (qué hacer tras el grace) vive aquí, no en el handler.
        """
        await asyncio.sleep(CALL_WS_GRACE_SECONDS)

        # Doble verificación: el usuario puede haber reconectado justo cuando el sleep
        # terminó pero antes de que task.cancel() inyectara CancelledError (race condition
        # cuando cancel() llega durante código síncrono como db.query).
        if call_manager.is_connected(call_id_str, user_id):
            logger.info(
                "grace_period_aborted call_id=%s user_id=%s (user reconected)",
                call_id_str, user_id,
            )
            return

        db: Session = db_factory()
        try:
            try:
                call_uuid = uuid.UUID(call_id_str)
            except ValueError:
                return
            llamada = db.query(Llamada).filter(Llamada.call_id == call_uuid).first()
            if llamada and llamada.estado in (EstadoLlamada.ACTIVE, EstadoLlamada.CONNECTING):
                self.end_call(db, user_id, call_id_str)
                await call_manager.broadcast(call_id_str, {
                    "type": "call_ended",
                    "reason": "network_loss",
                })
                await call_manager.close_call(call_id_str, "network_loss")
        except Exception as exc:
            logger.error(
                "handle_participant_disconnect error call_id=%s user_id=%s: %s",
                call_id_str, user_id, exc,
            )
        finally:
            db.close()

    # ------------------------------------------------------------------
    # Barrido de llamadas huérfanas (job periódico)
    # ------------------------------------------------------------------
    async def sweep_orphaned_calls(self, db: Session) -> int:
        """
        Termina llamadas atascadas en RINGING/CONNECTING/ACTIVE por más de
        ORPHANED_CALL_STALE_MINUTES. Cubre el caso donde el WS de
        señalización nunca llega a conectar (o se cae sin que el grace
        period se dispare nunca): sin este barrido esas llamadas quedan
        "vivas" para siempre y bloquean a cliente y proveedor para volver
        a llamarse entre sí (ver ESTADOS_ACTIVOS en initiate_call).
        Retorna la cantidad de llamadas cerradas.
        """
        limite = datetime.now() - timedelta(minutes=ORPHANED_CALL_STALE_MINUTES)
        referencia = func.coalesce(
            Llamada.aceptada_at, Llamada.timbrado_at, Llamada.iniciada_at
        )

        huerfanas = (
            db.query(Llamada)
            .filter(
                Llamada.estado.in_(list(ESTADOS_ACTIVOS)),
                referencia < limite,
            )
            .all()
        )

        count = 0
        for llamada in huerfanas:
            call_id_str = str(llamada.call_id)
            cliente_obj = db.query(Cliente).filter(Cliente.id == llamada.cliente_id).first()
            proveedor_obj = db.query(Proveedor).filter(Proveedor.id == llamada.proveedor_id).first()
            chat_mensaje_id = llamada.chat_mensaje_id

            llamada.estado = EstadoLlamada.ENDED
            llamada.finalizada_at = datetime.now()
            llamada.razon_fin = "orphaned_sweep"
            db.commit()

            if chat_mensaje_id:
                try:
                    update_call_mensaje(db, chat_mensaje_id, {"estado": "completada"})
                except Exception as exc:
                    logger.warning(
                        "chat_call_update_failed mensaje_id=%s error=%s",
                        chat_mensaje_id, exc,
                    )

            for obj in (cliente_obj, proveedor_obj):
                if obj:
                    _fcm_send(
                        devices=_get_user_devices(db, obj.usuario_id),
                        title="Llamada finalizada",
                        body="La llamada ha terminado",
                        data={"type": "call_ended", "call_id": call_id_str},
                    )

            # Best-effort: si por algún motivo sí hay una sesión WS colgada
            # (no debería, es justo el caso que este barrido cubre), avisarle.
            await call_manager.broadcast(call_id_str, {
                "type": "call_ended",
                "reason": "orphaned_sweep",
            })
            await call_manager.close_call(call_id_str, "orphaned_sweep")

            logger.warning(
                "call_orphaned_swept call_id=%s cliente_id=%s proveedor_id=%s",
                call_id_str, llamada.cliente_id, llamada.proveedor_id,
            )
            count += 1

        return count


def get_llamada_service() -> ILlamadaService:
    return LlamadaService()
