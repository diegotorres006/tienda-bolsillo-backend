import logging
from datetime import datetime
from typing import ClassVar

from fastapi import BackgroundTasks
from sqlalchemy.orm import Session

from tdservice.app.core.database import SessionLocal
from tdservice.app.models import (
    Cliente,
    Dispositivo,
    DispositivoUsuario,
    Oferta,
    Proveedor,
    Solicitud,
    Transaccion,
    Usuario,
)
from tdservice.app.models.enums import (
    ESTADOS_OFERTA_VISIBLES_EN_SOLICITUD,
    EstadoEntregaEnum,
    MetodoEntregaEnum,
    TipoEntregaOfertaEnum,
)
from tdservice.app.models.Notificacion import TipoNotificacion
from tdservice.app.repository.dispositivo_repository import (
    get_dispositivos_activos_por_usuarios,
)
from tdservice.app.repository.proveedor_cercania_repository import (
    usuarios_proveedores_en_radio,
)
from tdservice.app.repository.request_repository import (
    registrar_proveedores_avisados,
)
from tdservice.app.services.interfaces.notification_fcm_service import (
    INotificationService,
)
from tdservice.app.services import notification_delivery_trace_service as trace_service
from tdservice.app.services.notificacion_service import NotificacionService
from tdservice.app.utils.mensajes_fcm import (
    NotificationTypeEnum,
    parse_message,
)
from tdservice.notification.push import (
    build_push_message,
    is_invalid_token_exception,
    send_call_notification,
    send_each_push_notifications,
    send_mobile_push_notification,
    send_web_push_notification,
)

logger = logging.getLogger(__name__)


def _publicar_push(db: Session, usuario_id: int, message: dict) -> None:
    """Envía el push directo, sin condicionarlo a si el usuario tiene una
    conexión WebSocket viva.

    El único banner visible en foreground para estos tipos de notificación
    (pedido, oferta, pago, entrega, etc.) lo pinta el propio `onMessage` de
    FCM en el cliente -- el WS solo empuja refrescos de pantalla silenciosos
    (`pedido_actualizado`, `notificacion_nueva`), no un banner. Suprimir el
    push cuando el usuario está conectado por WS (como hacía antes vía
    PushNotificationEventHandler) dejaba al usuario sin campana Y sin
    banner. Ver TICKET-8/9 para el mecanismo de WS-vs-push, que sigue
    aplicando al chat (que sí tiene su propio banner por WS)."""
    NotificationService().send_to_user(db, usuario_id, message)


_METODO_ENTREGA_LABELS = {
    MetodoEntregaEnum.EN_LOCAL: "Retiro en el local",
    MetodoEntregaEnum.COURIER: "Envío a domicilio",
    MetodoEntregaEnum.PROPIO: "Envío a domicilio",
}


def _metodo_entrega_label(metodo_entrega) -> str:
    if metodo_entrega is None:
        return ""
    return _METODO_ENTREGA_LABELS.get(metodo_entrega, "")


_TIPO_ENTREGA_OFERTA_LABELS = {
    TipoEntregaOfertaEnum.RETIRO_TIENDA: "Retiro en el local",
    TipoEntregaOfertaEnum.ENVIO_DOMICILIO: "Envío a domicilio",
}


def _tipo_entrega_oferta_label(tipo_entrega) -> str:
    """Para OFFER_ACCEPTED: en ese momento todavía no existe la Entrega
    (se crea recién al procesar la transacción), pero la oferta ya guardó
    qué modalidad eligió el cliente en `tipo_entrega_seleccionado`."""
    if tipo_entrega is None:
        return ""
    return _TIPO_ENTREGA_OFERTA_LABELS.get(tipo_entrega, "")


def _nombre_cliente(db: Session, cliente_id: int | None, defecto: str = "") -> str:
    """Nombre visible del cliente.

    Vive en `clientes`, no en `usuarios`: seis tareas leían `Usuario.nombre`,
    que no existe, y morían con AttributeError dentro de su propio try —
    la notificación no llegaba a guardarse y no se notaba en la app.
    Mismo criterio que EntregaService._resolve_cliente_name.
    """
    if cliente_id is None:
        return defecto
    cliente = db.query(Cliente).filter(Cliente.id == cliente_id).first()
    if cliente is None:
        return defecto
    nombre = " ".join(
        parte
        for parte in (cliente.primer_nombre, cliente.apellido_paterno)
        if parte
    ).strip()
    return nombre or cliente.codigo_cliente or defecto


def _build_resumen(nombre: str | None, total: str | None, metodo_label: str | None) -> str:
    """Línea compacta 'quién · precio · método de entrega' — reutilizada por
    todas las notificaciones del ciclo de vida comercial de un pedido, en vez
    de repetir la categoría de la solicitud (que no dice nada útil)."""
    parts = [p for p in (nombre, f"${total}" if total else None, metodo_label) if p]
    return " · ".join(parts)


class NotificationService(INotificationService):
    """
    Servicio de notificaciones push.
    Envía solo a asociaciones cuenta-dispositivo activas (ver migración
    103 / repository.dispositivo_repository): una cuenta que ya cerró
    sesión o cambió de cuenta en un dispositivo compartido no debe seguir
    recibiendo push ahí.
    Los métodos públicos registran tareas en BackgroundTasks de FastAPI.
    Las tareas crean su propia SessionLocal (la sesión del request ya está cerrada).
    """

    def send_to_user(self, db: Session, usuario_id: int, message: dict) -> None:
        """Envía el mensaje FCM a todos los dispositivos activos del usuario."""
        self.send_to_users(db, [usuario_id], message)

    def send_to_users(self, db: Session, usuario_ids: list[int], message: dict) -> None:
        """Envía el mensaje FCM a todos los dispositivos activos de varios
        usuarios en un solo batch (`send_each`) en vez de un `send()`
        secuencial por dispositivo/usuario. Silencia errores por dispositivo."""
        if not usuario_ids:
            return

        asociaciones = get_dispositivos_activos_por_usuarios(db, usuario_ids)
        if not asociaciones:
            logger.debug(
                "send_to_users: sin dispositivos activos para usuario_ids=%s", usuario_ids
            )
            return

        # Una asociación puede quedar activa con el token ya en None (el token
        # murió y `_desactivar_token_muerto` lo limpió en `dispositivos`, pero
        # eso no toca `cuenta_dispositivo.activo` -- la fila sigue viniendo en
        # la consulta). `build_push_message`/`messaging.Message` exige un
        # `token` no vacío y explota con ValueError si no lo tiene; eso pasaba
        # FUERA de este try/except, así que un solo dispositivo con token nulo
        # abortaba el envío a TODOS los dispositivos del usuario, no solo al
        # roto -- lo silenciaba por completo sin loguear nada útil.
        asociaciones = [a for a in asociaciones if a.dispositivo.fcm_token_actual]
        if not asociaciones:
            logger.debug(
                "send_to_users: dispositivos activos sin token para usuario_ids=%s",
                usuario_ids,
            )
            return

        messages = [
            build_push_message(
                plataforma=a.dispositivo.plataforma,
                fcm_token=a.dispositivo.fcm_token_actual,
                title=message["title"],
                body=message["body"],
                data=message["data"],
            )
            for a in asociaciones
        ]

        # Instrumentación TEMPORAL de diagnóstico (ver investigación de
        # delay de notificaciones push) -- timestamps del tramo backend -> FCM.
        notif_type = (message.get("data") or {}).get("type", "")
        created_at_backend = datetime.now()
        sent_to_fcm_at = datetime.now()

        try:
            responses = send_each_push_notifications(messages)
        except Exception as exc:
            logger.warning(
                "send_to_users: fallo el batch FCM (%s dispositivos): %s",
                len(messages), exc,
            )
            trace_service.record_batch_sent(
                db,
                asociaciones=asociaciones,
                notif_type=notif_type,
                created_at_backend=created_at_backend,
                sent_to_fcm_at=sent_to_fcm_at,
                fcm_response_at=datetime.now(),
                responses=None,
                batch_error=str(exc),
            )
            return

        trace_service.record_batch_sent(
            db,
            asociaciones=asociaciones,
            notif_type=notif_type,
            created_at_backend=created_at_backend,
            sent_to_fcm_at=sent_to_fcm_at,
            fcm_response_at=datetime.now(),
            responses=responses,
        )

        for asociacion, resp in zip(asociaciones, responses):
            if resp.success:
                continue
            if is_invalid_token_exception(resp.exception):
                self._desactivar_token_muerto(db, asociacion)
            else:
                logger.warning(
                    "send_to_users error device_id=%s usuario_id=%s: %s",
                    asociacion.device_id, asociacion.usuario_id, resp.exception,
                )

    def _desactivar_token_muerto(self, db: Session, asociacion) -> None:
        """Token inválido (desinstalado/expirado): se limpia en `dispositivos`
        (afecta a todas las cuentas que comparten ese dispositivo físico) y
        en la tabla legacy `dispositivos_usuario` (todavía leída por la
        señalización de llamadas)."""
        logger.info(
            "send_to_users: token muerto device_id=%s usuario_id=%s",
            asociacion.device_id, asociacion.usuario_id,
        )
        token = asociacion.dispositivo.fcm_token_actual
        asociacion.dispositivo.fcm_token_actual = None
        if token:
            db.query(DispositivoUsuario).filter(
                DispositivoUsuario.fcm_token == token
            ).delete(synchronize_session=False)
        db.commit()

    def send_data_only_to_users(self, usuario_id: int, data: dict) -> None:
        """Push data-only (sin title/body -- el cliente arma su propio
        banner, igual que las llamadas) a todos los dispositivos activos
        de un usuario. Usado por el chat, que ya decide por su cuenta si
        hace falta caer a FCM (WS ya intentado y falló/no había
        conexión) -- no pasa por UserNotificationEvent porque ese exige
        un mensaje con title/body para PushNotificationEventHandler."""
        db = SessionLocal()
        try:
            asociaciones = get_dispositivos_activos_por_usuarios(db, [usuario_id])
            for asociacion in asociaciones:
                token = asociacion.dispositivo.fcm_token_actual
                if not token:
                    continue
                try:
                    send_call_notification(fcm_token=token, data=data)
                except Exception as exc:
                    logger.warning(
                        "send_data_only_to_users token=...%s error=%s",
                        token[-8:], exc,
                    )
        finally:
            db.close()

    def send_call_signal_to_devices(
        self,
        devices: list[Dispositivo],
        title: str,
        body: str,
        data: dict,
    ) -> None:
        """Señalización de llamadas (Agora): a propósito NO pasa por
        `get_dispositivos_activos_por_usuarios` -- llamada_service.py
        resuelve los dispositivos vía `Dispositivo`/`CuentaDispositivo`
        sin filtrar por cuenta activa (TICKET-13), porque una llamada
        entrante debe sonar en cualquier cuenta guardada en el
        dispositivo, no solo la que está en sesión ahora mismo. `devices`
        ya viene resuelto por el caller.

        Móvil → send_call_notification (data-only, alta prioridad);
        Web → send_web_push_notification (con notification payload)."""
        for device in devices:
            token = device.fcm_token_actual
            if not token:
                continue
            try:
                if device.plataforma == "web":
                    send_web_push_notification(
                        fcm_token=token, title=title, body=body, data=data
                    )
                else:
                    mobile_data = {**data, "title": title, "body": body}
                    send_call_notification(fcm_token=token, data=mobile_data)
            except Exception as exc:
                logger.warning(
                    "send_call_signal_to_devices failed device_id=%s token_prefix=%s error=%s",
                    device.device_id,
                    (device.fcm_token_actual or "")[:12],
                    exc,
                )

    def send_test_ping(self, db: Session, usuario_id: int) -> list[dict]:
        """Ping-Pong de prueba (solo desarrollo, ver POST /fcm/test/{id}).
        Devuelve el resultado por dispositivo -- por eso es una llamada
        directa y no un evento fire-and-forget, igual que
        delivery_reminder_service.py necesita el dict de vuelta."""
        devices = (
            db.query(DispositivoUsuario)
            .filter(DispositivoUsuario.usuario_id == usuario_id)
            .all()
        )
        results = []
        for device in devices:
            try:
                if device.plataforma == "web":
                    send_web_push_notification(
                        fcm_token=device.fcm_token,
                        title="Ping-Pong Test",
                        body="Prueba de notificación",
                        data={"type": "PING_PONG", "user_id": str(usuario_id)},
                    )
                else:
                    send_mobile_push_notification(
                        fcm_token=device.fcm_token,
                        title="Ping-Pong Test",
                        body="Prueba de notificación",
                        data={"type": "GENERAL"},
                    )
                results.append({"device_id": device.id, "status": "sent"})
            except Exception as exc:
                results.append(
                    {"device_id": device.id, "status": "failed", "error": str(exc)}
                )
        return results

    def _resumen_datos(self, db: Session, tx: "Transaccion | None") -> dict:
        """A partir de una transacción, resuelve nombre del proveedor,
        nombre del cliente y método de entrega — las piezas que arman el
        resumen compacto ('quién · precio · método de entrega') de las
        notificaciones comerciales, reutilizadas en vez de repetir estas
        mismas queries en cada tarea."""
        provider_name = ""
        cliente_name = ""
        metodo_label = ""
        total = ""
        if tx is None:
            return {
                "provider_name": provider_name,
                "cliente_name": cliente_name,
                "metodo_label": metodo_label,
                "total": total,
            }

        if tx.orden_id:
            oferta = db.query(Oferta).filter(Oferta.id == tx.orden_id).first()
            if oferta:
                provider_name = (
                    db.query(Proveedor.nombre_comercial)
                    .filter(Proveedor.id == oferta.proveedor_id)
                    .scalar()
                ) or ""
                raw = oferta.total_final if oferta.total_final is not None else oferta.total
                total = f"{float(raw):.2f}" if raw is not None else ""

        cliente_name = _nombre_cliente(db, tx.cliente_id, cliente_name)

        if tx.entrega:
            metodo_label = _metodo_entrega_label(tx.entrega.metodo_entrega)

        return {
            "provider_name": provider_name,
            "cliente_name": cliente_name,
            "metodo_label": metodo_label,
            "total": total,
        }

    # -----------------------------------------------------------------------
    # Métodos públicos — registran la tarea en BackgroundTasks
    # -----------------------------------------------------------------------

    def new_offer_to_client_notify(
        self,
        background_tasks: BackgroundTasks,
        oferta_id: int,
        proveedor_id: int,
        solicitud_id: int,
        items_count: int,
        total: str,
    ) -> None:
        """Registra notificación al cliente de nueva oferta."""
        background_tasks.add_task(
            self._task_new_offer_to_client,
            oferta_id, proveedor_id, solicitud_id, items_count, total,
        )

    def offer_updated_to_client_notify(
        self,
        background_tasks: BackgroundTasks,
        oferta_id: int,
        proveedor_id: int,
        solicitud_id: int,
        total: str,
    ) -> None:
        """Registra notificación al cliente de oferta actualizada."""
        background_tasks.add_task(
            self._task_offer_updated_to_client,
            oferta_id, proveedor_id, solicitud_id, total,
        )

    def request_updated_to_providers_notify(
        self,
        background_tasks: BackgroundTasks,
        solicitud_id: int,
        titulo: str,
    ) -> None:
        """Registra notificación a proveedores con ofertas activas de que la solicitud cambió."""
        background_tasks.add_task(
            self._task_request_updated_to_providers,
            solicitud_id, titulo,
        )

    def new_request_to_matching_providers_notify(
        self,
        background_tasks: BackgroundTasks,
        solicitud_id: int,
        titulo: str,
        categoria_ids: set[int],
    ) -> None:
        """Registra notificación a proveedores con categorías compatibles de nueva solicitud."""
        if not categoria_ids:
            return
        background_tasks.add_task(
            self._task_new_request_to_providers,
            solicitud_id, titulo, categoria_ids,
        )

    def offer_accepted_to_provider_notify(
        self,
        background_tasks: BackgroundTasks,
        oferta_id: int,
        proveedor_id: int,
        solicitud_id: int,
        total: str,
    ) -> None:
        """Registra notificación al proveedor ganador de que su oferta fue aceptada."""
        background_tasks.add_task(
            self._task_offer_accepted_to_provider,
            oferta_id, proveedor_id, solicitud_id, total,
        )

    def transaction_validated_to_client_notify(
        self,
        background_tasks: BackgroundTasks,
        cliente_id: int,
        transaccion_id: int,
        orden_id: int | None,
    ) -> None:
        """Registra notificación al cliente de que el pago fue confirmado."""
        background_tasks.add_task(
            self._task_transaction_validated_to_client,
            cliente_id, transaccion_id, orden_id,
        )

    @staticmethod
    def transaction_rejected_to_client_notify(
        background_tasks: BackgroundTasks,
        cliente_id: int,
        transaccion_id: int,
        orden_id: int | None,
        detalle: str = "",
    ) -> None:
        """Registra notificación al cliente de que su comprobante fue anulado.

        `detalle` lleva el motivo del rechazo: sin él, el cliente vuelve a
        subir el mismo comprobante sin saber qué corregir."""
        background_tasks.add_task(
            NotificationService._task_transaction_rejected_to_client,
            cliente_id, transaccion_id, orden_id, detalle,
        )

    def order_confirmed_to_client_notify(
        self,
        background_tasks: BackgroundTasks,
        cliente_id: int,
        transaccion_id: int,
        orden_id: int | None,
    ) -> None:
        """Confirma al cliente su propio pedido con pago en el local (sin
        comprobante que validar): la Entrega ya se creó en el mismo request."""
        background_tasks.add_task(
            self._task_order_confirmed_to_client,
            cliente_id, transaccion_id, orden_id,
        )

    def payment_submitted_to_client_notify(
        self,
        background_tasks: BackgroundTasks,
        cliente_id: int,
        transaccion_id: int,
        orden_id: int | None,
    ) -> None:
        """Confirma al cliente que su comprobante quedó enviado, a la espera
        de que el proveedor lo valide (todavía no existe Entrega)."""
        background_tasks.add_task(
            self._task_payment_submitted_to_client,
            cliente_id, transaccion_id, orden_id,
        )

    def delivery_confirmed_to_provider_notify(
        self,
        background_tasks: BackgroundTasks,
        proveedor_id: int,
        transaccion_id: int,
        orden_id: int | None,
        cliente_id: int | None = None,
    ) -> None:
        """Registra notificación al proveedor de que el cliente confirmó la entrega."""
        background_tasks.add_task(
            self._task_delivery_confirmed_to_provider,
            proveedor_id, transaccion_id, orden_id, cliente_id,
        )

    _ESTADO_ENTREGA_MENSAJES: ClassVar[dict[EstadoEntregaEnum, str]] = {
        EstadoEntregaEnum.PENDIENTE_PREPARACION: "Tu pedido está pendiente de preparación.",
        EstadoEntregaEnum.EN_PREPARACION: "Se está preparando tu pedido.",
        EstadoEntregaEnum.LISTO_PARA_RETIRO: "Tu pedido está listo para retiro.",
        EstadoEntregaEnum.EN_CAMINO: "Tu pedido está en camino.",
        EstadoEntregaEnum.INCIDENCIA: "Hay una incidencia con tu pedido.",
        EstadoEntregaEnum.COMPLETADA: "Tu pedido fue entregado.",
        EstadoEntregaEnum.CANCELADA: "Tu pedido fue cancelado.",
    }

    def delivery_status_updated_to_client_notify(
        self,
        background_tasks: BackgroundTasks,
        cliente_id: int,
        transaccion_id: int,
        orden_id: int | None,
        nuevo_estado: EstadoEntregaEnum,
    ) -> None:
        """Registra notificación al cliente de cambio de estado de entrega."""
        estado_mensaje = self._ESTADO_ENTREGA_MENSAJES.get(
            nuevo_estado, "El estado de tu pedido fue actualizado."
        )
        background_tasks.add_task(
            self._task_delivery_status_updated_to_client,
            cliente_id, transaccion_id, orden_id, estado_mensaje, nuevo_estado.value,
        )

    def identity_solicitud_approved_to_client_notify(
        self,
        background_tasks: BackgroundTasks,
        cliente_id: int,
        solicitud_id: int,
    ) -> None:
        """Registra notificación al cliente de que su Nivel 1 fue aprobado."""
        background_tasks.add_task(
            self._task_identity_solicitud_approved_to_client, cliente_id, solicitud_id,
        )

    def identity_solicitud_rejected_to_client_notify(
        self,
        background_tasks: BackgroundTasks,
        cliente_id: int,
        solicitud_id: int,
        motivo: str,
    ) -> None:
        """Registra notificación al cliente de que su solicitud fue rechazada."""
        background_tasks.add_task(
            self._task_identity_solicitud_rejected_to_client, cliente_id, solicitud_id, motivo,
        )

    def identity_solicitud_approved_to_provider_notify(
        self,
        background_tasks: BackgroundTasks,
        proveedor_id: int,
        solicitud_id: int,
        es_cuenta: bool,
    ) -> None:
        """Registra notificación al proveedor de que su Nivel 1 (o, si
        es_cuenta, una cuenta bancaria agregada después) fue aprobado."""
        background_tasks.add_task(
            self._task_identity_solicitud_approved_to_provider,
            proveedor_id, solicitud_id, es_cuenta,
        )

    def identity_solicitud_rejected_to_provider_notify(
        self,
        background_tasks: BackgroundTasks,
        proveedor_id: int,
        solicitud_id: int,
        motivo: str,
        es_cuenta: bool,
    ) -> None:
        """Registra notificación al proveedor de que su solicitud (de
        identidad o, si es_cuenta, de una cuenta bancaria) fue rechazada."""
        background_tasks.add_task(
            self._task_identity_solicitud_rejected_to_provider,
            proveedor_id, solicitud_id, motivo, es_cuenta,
        )

    def offer_retracted_location_changed_notify(
        self,
        background_tasks: BackgroundTasks,
        oferta_id: int,
    ) -> None:
        """HU-3: registra notificación al proveedor de que su oferta ACTIVO
        quedó fuera de cobertura porque el cliente movió la ubicación del
        pedido."""
        background_tasks.add_task(self._task_offer_retracted_to_provider, oferta_id)

    def internal_note_added_notify(
        self,
        background_tasks: BackgroundTasks,
        solicitud_id: int,
        destinatario_usuario_ids: list[int],
        autor_nombre: str,
        mensaje: str,
    ) -> None:
        """Fase 3 / HU-2b: avisa al resto de la red (dueño + sucursales,
        menos quien escribió) que hay una nota nueva en el hilo de esta
        Solicitud."""
        background_tasks.add_task(
            self._task_internal_note_added,
            solicitud_id,
            destinatario_usuario_ids,
            autor_nombre,
            mensaje,
        )

    def account_closed_cleanup_notify(
        self,
        proveedor_usuario_ids: list[int],
        cliente_usuario_ids: list[int],
    ) -> None:
        """Avisa a las contrapartes cuyos pedidos/ofertas se cancelaron
        automáticamente al eliminar/suspender una cuenta (ver
        AccountDeletionService.auto_cancel_pending_activity). Se ejecuta en
        línea (sin BackgroundTasks: ese servicio no lo tiene disponible) y
        manda un solo aviso por persona sin importar cuántos de sus
        pedidos/ofertas se vieron afectados -- no uno por ítem.
        """
        _db = SessionLocal()
        try:
            if proveedor_usuario_ids:
                message = parse_message(
                    NotificationTypeEnum.OFFER_CANCELLED_ACCOUNT_CLOSED, {}
                )
                for usuario_id in proveedor_usuario_ids:
                    NotificacionService().save_safe(
                        usuario_id=usuario_id,
                        title=message["title"],
                        body=message["body"],
                        notif_type=TipoNotificacion.OFFER_CANCELLED_ACCOUNT_CLOSED.value,
                        data=message["data"],
                    )
                self.send_to_users(_db, proveedor_usuario_ids, message)

            if cliente_usuario_ids:
                message = parse_message(
                    NotificationTypeEnum.OFFER_WITHDRAWN_ACCOUNT_CLOSED, {}
                )
                for usuario_id in cliente_usuario_ids:
                    NotificacionService().save_safe(
                        usuario_id=usuario_id,
                        title=message["title"],
                        body=message["body"],
                        notif_type=TipoNotificacion.OFFER_WITHDRAWN_ACCOUNT_CLOSED.value,
                        data=message["data"],
                    )
                self.send_to_users(_db, cliente_usuario_ids, message)
        except Exception as exc:
            logger.warning("account_closed_cleanup_notify error: %s", exc)
        finally:
            _db.close()

    def delivery_confirmation_reminder_to_client(
        self,
        db: Session,
        usuario_id: int,
        transaccion_id: int,
        titulo: str,
        estado_entrega: str,
    ) -> dict:
        """Envía recordatorio de confirmación al cliente (uso síncrono en worker)."""
        tx = db.query(Transaccion).filter(Transaccion.id == transaccion_id).first()
        datos = self._resumen_datos(db, tx)
        resumen = _build_resumen(
            datos["provider_name"], datos["total"], datos["metodo_label"]
        )
        message = parse_message(
            NotificationTypeEnum.DELIVERY_CONFIRMATION_REMINDER_CLIENT,
            {
                "titulo": titulo,
                "resumen": resumen,
                "transaccion_id": str(transaccion_id),
                "estado_entrega": estado_entrega,
            },
        )
        NotificacionService().save_safe(
            usuario_id=usuario_id,
            title=message["title"],
            body=message["body"],
            notif_type=TipoNotificacion.DELIVERY_CONFIRMATION_REMINDER_CLIENT.value,
            data=message["data"],
        )
        _publicar_push(db, usuario_id, message)
        return message

    def delivery_preparation_reminder_to_provider(
        self,
        db: Session,
        usuario_id: int,
        transaccion_id: int,
        titulo: str,
        estado_entrega: str,
    ) -> dict:
        """Envía recordatorio de preparación/despacho al proveedor (uso síncrono en worker)."""
        tx = db.query(Transaccion).filter(Transaccion.id == transaccion_id).first()
        datos = self._resumen_datos(db, tx)
        resumen = _build_resumen(
            datos["cliente_name"], datos["total"], datos["metodo_label"]
        )
        message = parse_message(
            NotificationTypeEnum.DELIVERY_PREPARATION_REMINDER_PROVIDER,
            {
                "titulo": titulo,
                "resumen": resumen,
                "transaccion_id": str(transaccion_id),
                "estado_entrega": estado_entrega,
            },
        )
        NotificacionService().save_safe(
            usuario_id=usuario_id,
            title=message["title"],
            body=message["body"],
            notif_type=TipoNotificacion.DELIVERY_PREPARATION_REMINDER_PROVIDER.value,
            data=message["data"],
        )
        _publicar_push(db, usuario_id, message)
        return message

    def new_payment_voucher_to_provider_notify(
        self,
        background_tasks: BackgroundTasks,
        proveedor_id: int,
        transaccion_id: int,
        total: str,
    ) -> None:
        """Registra notificación al proveedor de que el cliente subió comprobante de pago."""
        background_tasks.add_task(
            self._task_new_payment_voucher_to_provider,
            proveedor_id, transaccion_id, total,
        )

    def new_local_payment_to_provider_notify(
        self,
        background_tasks: BackgroundTasks,
        proveedor_id: int,
        transaccion_id: int,
        total: str,
    ) -> None:
        """Registra notificación al proveedor de un pedido pagado en el
        local: no hay comprobante que revisar, el pedido ya está listo
        para preparar."""
        background_tasks.add_task(
            self._task_new_local_payment_to_provider,
            proveedor_id, transaccion_id, total,
        )

    def low_rating_to_provider_notify(
        self,
        background_tasks: BackgroundTasks,
        proveedor_usuario_id: int,
        transaccion_id: int,
        puntuacion: int,
        comentario: str | None,
    ) -> None:
        """Registra notificación al proveedor de que recibió una calificación baja (<=3)."""
        background_tasks.add_task(
            self._task_low_rating_to_provider,
            proveedor_usuario_id, transaccion_id, puntuacion, comentario,
        )

    # -----------------------------------------------------------------------
    # Tasks privadas — cada una crea su propia SessionLocal
    # -----------------------------------------------------------------------

    def _task_new_offer_to_client(
        self,
        oferta_id: int,
        proveedor_id: int,
        solicitud_id: int,
        items_count: int,
        total: str,
    ) -> None:
        _db = SessionLocal()
        try:
            user = (
                _db.query(Usuario)
                .join(Cliente, Cliente.usuario_id == Usuario.id)
                .join(Solicitud, Solicitud.cliente_id == Cliente.id)
                .join(Oferta, Oferta.solicitud_id == Solicitud.id)
                .filter(Oferta.id == oferta_id)
                .one_or_none()
            )
            if not user:
                return
            provider_name = (
                _db.query(Proveedor.nombre_comercial)
                .filter(Proveedor.id == proveedor_id)
                .scalar()
            ) or "Proveedor"
            message = parse_message(
                NotificationTypeEnum.NEW_OFFER,
                {
                    "provider_name": provider_name,
                    "items_count": items_count,
                    "total": total,
                    "solicitud_id": str(solicitud_id),
                    "offer_id": str(oferta_id),
                },
            )
            NotificacionService().save_safe(
                usuario_id=user.id,
                title=message["title"],
                body=message["body"],
                notif_type=TipoNotificacion.NEW_OFFER.value,
                data=message["data"],
            )
            self.send_to_user(_db, user.id, message)
        except Exception as exc:
            logger.warning("_task_new_offer_to_client error: %s", exc)
        finally:
            _db.close()

    def _task_offer_updated_to_client(
        self,
        oferta_id: int,
        proveedor_id: int,
        solicitud_id: int,
        total: str,
    ) -> None:
        _db = SessionLocal()
        try:
            user = (
                _db.query(Usuario)
                .join(Cliente, Cliente.usuario_id == Usuario.id)
                .join(Solicitud, Solicitud.cliente_id == Cliente.id)
                .join(Oferta, Oferta.solicitud_id == Solicitud.id)
                .filter(Oferta.id == oferta_id)
                .one_or_none()
            )
            if not user:
                return
            provider_name = (
                _db.query(Proveedor.nombre_comercial)
                .filter(Proveedor.id == proveedor_id)
                .scalar()
            ) or "Proveedor"
            message = parse_message(
                NotificationTypeEnum.OFFER_UPDATED,
                {
                    "provider_name": provider_name,
                    "total": total,
                    "solicitud_id": str(solicitud_id),
                    "offer_id": str(oferta_id),
                },
            )
            NotificacionService().save_safe(
                usuario_id=user.id,
                title=message["title"],
                body=message["body"],
                notif_type=TipoNotificacion.OFFER_UPDATED.value,
                data=message["data"],
            )
            self.send_to_user(_db, user.id, message)
        except Exception as exc:
            logger.warning("_task_offer_updated_to_client error: %s", exc)
        finally:
            _db.close()

    def _task_request_updated_to_providers(self, solicitud_id: int, titulo: str) -> None:
        _db = SessionLocal()
        try:
            rows = (
                _db.query(Proveedor.usuario_id)
                .join(Oferta, Oferta.proveedor_id == Proveedor.id)
                .filter(
                    Oferta.solicitud_id == solicitud_id,
                    Oferta.estado.in_(ESTADOS_OFERTA_VISIBLES_EN_SOLICITUD),
                )
                .all()
            )
            if not rows:
                return
            message = parse_message(
                NotificationTypeEnum.REQUEST_UPDATED,
                {"titulo": titulo, "solicitud_id": str(solicitud_id)},
            )
            usuario_ids = [usuario_id for (usuario_id,) in rows]
            for usuario_id in usuario_ids:
                NotificacionService().save_safe(
                    usuario_id=usuario_id,
                    title=message["title"],
                    body=message["body"],
                    notif_type=TipoNotificacion.REQUEST_UPDATED.value,
                    data=message["data"],
                )
            self.send_to_users(_db, usuario_ids, message)
        except Exception as exc:
            logger.warning("_task_request_updated_to_providers error: %s", exc)
        finally:
            _db.close()

    def _task_new_request_to_providers(
        self,
        solicitud_id: int,
        titulo: str,
        categoria_ids: set[int],
        usuario_ids: list[int] | None = None,
    ) -> None:
        _db = SessionLocal()
        try:
            solicitud = _db.query(Solicitud).filter(Solicitud.id == solicitud_id).first()
            if solicitud is None:
                return

            # Categoría y cercanía: avisar a un negocio que está fuera del
            # radio del pedido no le sirve a nadie y le enseña a ignorar los
            # avisos que sí puede atender. `usuario_ids` acota todavía más:
            # al ampliar el radio solo se avisa a la franja que recién entra.
            if usuario_ids is None:
                usuario_ids = usuarios_proveedores_en_radio(
                    _db,
                    categoria_ids,
                    solicitud.latitud,
                    solicitud.longitud,
                    solicitud.radio_busqueda_km,
                )
            if not usuario_ids:
                return
            descripcion = solicitud.descripcion or titulo
            message = parse_message(
                NotificationTypeEnum.NEW_REQUEST,
                {
                    "titulo": titulo,
                    "descripcion": descripcion,
                    "solicitud_id": str(solicitud_id),
                },
            )
            for usuario_id in usuario_ids:
                NotificacionService().save_safe(
                    usuario_id=usuario_id,
                    title=message["title"],
                    body=message["body"],
                    notif_type=TipoNotificacion.NEW_REQUEST.value,
                    data=message["data"],
                )
            self.send_to_users(_db, usuario_ids, message)

            # HU-10: este es el único embudo del aviso de pedido nuevo --
            # publicación, republicación y cada escalón del radio pasan por
            # acá. Registrarlo en este punto es lo que le permite a la
            # ampliación preguntar "a quién no le sonó" en vez de deducirlo de
            # la geometría. Va al final a propósito: si algo falló antes, no
            # queda constancia y el próximo escalón reintenta.
            registrar_proveedores_avisados(_db, solicitud_id, usuario_ids)
        except Exception as exc:
            logger.warning("_task_new_request_to_providers error: %s", exc)
        finally:
            _db.close()

    def delivery_registered_to_client_notify(
        self,
        cliente_id: int,
        transaccion_id: int,
        orden_id: int | None,
        con_prueba: bool,
    ) -> None:
        """Avisa al cliente que su entrega quedó registrada.

        El texto cambia según haya prueba: con código el pedido se cierra solo
        y el aviso sirve para reclamar a tiempo; sin código el cierre depende
        de él, así que hay que pedirle acción explícita.
        """
        detalle = (
            "Si algo no está bien, repórtalo. Si no, el pedido se cierra solo."
            if con_prueba
            else "El negocio lo marcó como entregado sin tu código. "
            "Confirma que lo recibiste o repórtalo."
        )
        self._notificar_entrega(
            cliente_id,
            Cliente,
            NotificationTypeEnum.DELIVERY_REGISTERED,
            TipoNotificacion.DELIVERY_REGISTERED,
            transaccion_id,
            orden_id,
            {"detalle": detalle},
        )

    def request_expired_to_client_notify(
        self,
        cliente_id: int,
        solicitud_id: int,
        titulo: str,
        sin_ofertas: bool,
    ) -> None:
        """Avisa al cliente que su pedido venció.

        El texto cambia si nadie ofertó: ahí el mensaje útil no es "se venció"
        sino "vuelve a publicarlo", que es la única acción que le queda.
        """
        _db = SessionLocal()
        try:
            usuario_id = (
                _db.query(Cliente.usuario_id).filter(Cliente.id == cliente_id).scalar()
            )
            if not usuario_id:
                return

            message = parse_message(
                NotificationTypeEnum.REQUEST_EXPIRED,
                {
                    "titulo": titulo or "tu pedido",
                    "detalle": (
                        "Ningún negocio alcanzó a ofertarte. Puedes volver a "
                        "publicarlo en un toque."
                        if sin_ofertas
                        else "Pasó el plazo sin que aceptaras una oferta."
                    ),
                    "solicitud_id": str(solicitud_id),
                },
            )
            NotificacionService().save_safe(
                usuario_id=usuario_id,
                title=message["title"],
                body=message["body"],
                notif_type=TipoNotificacion.REQUEST_EXPIRED.value,
                data=message["data"],
            )
            self.send_to_user(_db, usuario_id, message)
        except Exception as exc:
            logger.warning("request_expired_to_client_notify error: %s", exc)
        finally:
            _db.close()

    def dispute_resolved_notify(
        self,
        cliente_id: int,
        proveedor_id: int,
        transaccion_id: int,
        orden_id: int | None,
        a_favor_cliente: bool,
    ) -> None:
        """Cada lado recibe qué significa la resolución para él, no un texto
        neutro que los obligue a interpretar quién ganó."""
        textos = {
            True: (
                "Resolvimos a tu favor. El negocio debe devolverte el pago.",
                "El reclamo se resolvió a favor del cliente. Debes gestionar la devolución.",
            ),
            False: (
                "Revisamos tu reclamo y el pedido quedó cerrado.",
                "El reclamo se resolvió a tu favor. El pedido quedó cerrado.",
            ),
        }[a_favor_cliente]

        for perfil_id, modelo, detalle in (
            (cliente_id, Cliente, textos[0]),
            (proveedor_id, Proveedor, textos[1]),
        ):
            self._notificar_entrega(
                perfil_id,
                modelo,
                NotificationTypeEnum.DISPUTE_RESOLVED,
                TipoNotificacion.DISPUTE_RESOLVED,
                transaccion_id,
                orden_id,
                {"detalle": detalle},
            )

    def dispute_opened_to_provider_notify(
        self,
        proveedor_id: int,
        transaccion_id: int,
        orden_id: int | None,
    ) -> None:
        self._notificar_entrega(
            proveedor_id,
            Proveedor,
            NotificationTypeEnum.DISPUTE_OPENED,
            TipoNotificacion.DISPUTE_OPENED,
            transaccion_id,
            orden_id,
        )

    def order_auto_closed_notify(
        self,
        cliente_id: int,
        proveedor_id: int,
        transaccion_id: int,
        orden_id: int | None,
    ) -> None:
        """El cierre automático le llega a ambos: para el cliente cierra su
        ventana de reclamo, para el proveedor cierra la venta."""
        for perfil_id, modelo in ((cliente_id, Cliente), (proveedor_id, Proveedor)):
            self._notificar_entrega(
                perfil_id,
                modelo,
                NotificationTypeEnum.ORDER_AUTO_CLOSED,
                TipoNotificacion.ORDER_AUTO_CLOSED,
                transaccion_id,
                orden_id,
            )

    def _notificar_entrega(
        self,
        perfil_id: int,
        modelo,
        tipo: NotificationTypeEnum,
        tipo_persistente: TipoNotificacion,
        transaccion_id: int,
        orden_id: int | None,
        extra: dict | None = None,
    ) -> None:
        """Los avisos del cierre de entrega comparten forma: resolver el
        usuario del perfil, enviar y persistir."""
        _db = SessionLocal()
        try:
            usuario_id = (
                _db.query(modelo.usuario_id).filter(modelo.id == perfil_id).scalar()
            )
            if not usuario_id:
                return

            datos = {
                "transaccion_id": str(transaccion_id),
                "offer_id": str(orden_id) if orden_id is not None else "",
            }
            datos.update(extra or {})

            message = parse_message(tipo, datos)
            NotificacionService().save_safe(
                usuario_id=usuario_id,
                title=message["title"],
                body=message["body"],
                notif_type=tipo_persistente.value,
                data=message["data"],
            )
            _publicar_push(_db, usuario_id, message)
        except Exception as exc:
            logger.warning("_notificar_entrega (%s) error: %s", tipo.value, exc)
        finally:
            _db.close()

    def order_awaiting_provider_notify(
        self,
        oferta_id: int,
        solicitud_id: int,
        proveedor_id: int,
        minutos_sla: int,
    ) -> None:
        """Avisa al proveedor que tiene un pedido esperando su confirmación."""
        _db = SessionLocal()
        try:
            usuario_id = (
                _db.query(Proveedor.usuario_id)
                .filter(Proveedor.id == proveedor_id)
                .scalar()
            )
            if not usuario_id:
                return

            solicitud = (
                _db.query(Solicitud).filter(Solicitud.id == solicitud_id).first()
            )
            message = parse_message(
                NotificationTypeEnum.ORDER_AWAITING_PROVIDER,
                {
                    "titulo": (solicitud.titulo if solicitud else None) or "un pedido",
                    "minutos": str(minutos_sla),
                    "solicitud_id": str(solicitud_id),
                    "offer_id": str(oferta_id),
                },
            )
            NotificacionService().save_safe(
                usuario_id=usuario_id,
                title=message["title"],
                body=message["body"],
                notif_type=TipoNotificacion.ORDER_AWAITING_PROVIDER.value,
                data=message["data"],
            )
            self.send_to_user(_db, usuario_id, message)
        except Exception as exc:
            logger.warning("order_awaiting_provider_notify error: %s", exc)
        finally:
            _db.close()

    def order_confirmation_to_client_notify(
        self,
        oferta_id: int,
        solicitud_id: int,
        cliente_id: int,
        confirmado: bool,
    ) -> None:
        """Le dice al cliente si el negocio tomó su pedido o no.

        Un mismo método para las dos salidas porque el cliente vive el rechazo
        y el vencimiento igual: su pedido volvió a estar disponible.
        """
        _db = SessionLocal()
        try:
            usuario_id = (
                _db.query(Cliente.usuario_id).filter(Cliente.id == cliente_id).scalar()
            )
            if not usuario_id:
                return

            solicitud = (
                _db.query(Solicitud).filter(Solicitud.id == solicitud_id).first()
            )
            tipo = (
                NotificationTypeEnum.ORDER_CONFIRMED_BY_PROVIDER
                if confirmado
                else NotificationTypeEnum.ORDER_DECLINED_BY_PROVIDER
            )
            tipo_persistente = (
                TipoNotificacion.ORDER_CONFIRMED_BY_PROVIDER
                if confirmado
                else TipoNotificacion.ORDER_DECLINED_BY_PROVIDER
            )
            message = parse_message(
                tipo,
                {
                    "titulo": (solicitud.titulo if solicitud else None) or "tu pedido",
                    "solicitud_id": str(solicitud_id),
                    "offer_id": str(oferta_id),
                },
            )
            NotificacionService().save_safe(
                usuario_id=usuario_id,
                title=message["title"],
                body=message["body"],
                notif_type=tipo_persistente.value,
                data=message["data"],
            )
            self.send_to_user(_db, usuario_id, message)
        except Exception as exc:
            logger.warning("order_confirmation_to_client_notify error: %s", exc)
        finally:
            _db.close()

    def reservation_expiring_notify(
        self,
        oferta_id: int,
        solicitud_id: int,
        cliente_id: int,
        minutos_restantes: int,
    ) -> None:
        """Avisa al cliente que su ventana de pago está por vencer.

        Solo al cliente: es el único que puede evitarlo, y avisarle al
        proveedor de algo que no puede resolver sería ruido.
        Se ejecuta en línea, igual que el aviso de vencimiento.
        """
        _db = SessionLocal()
        try:
            usuario_id = (
                _db.query(Cliente.usuario_id).filter(Cliente.id == cliente_id).scalar()
            )
            if not usuario_id:
                return

            solicitud = (
                _db.query(Solicitud).filter(Solicitud.id == solicitud_id).first()
            )
            titulo = (solicitud.titulo if solicitud else None) or "tu pedido"

            message = parse_message(
                NotificationTypeEnum.RESERVATION_EXPIRING,
                {
                    "titulo": titulo,
                    "minutos": str(minutos_restantes),
                    "solicitud_id": str(solicitud_id),
                    "offer_id": str(oferta_id),
                },
            )
            NotificacionService().save_safe(
                usuario_id=usuario_id,
                title=message["title"],
                body=message["body"],
                notif_type=TipoNotificacion.RESERVATION_EXPIRING.value,
                data=message["data"],
            )
            self.send_to_user(_db, usuario_id, message)
        except Exception as exc:
            logger.warning("reservation_expiring_notify error: %s", exc)
        finally:
            _db.close()

    def reservation_expired_notify(
        self,
        oferta_id: int,
        solicitud_id: int,
        cliente_id: int,
        proveedor_id: int,
    ) -> None:
        """Avisa a ambos lados que la reserva venció sin pago.

        Se ejecuta en línea, no vía BackgroundTasks: el disparador es el job
        de reservas, no un request — nadie está esperando una respuesta HTTP.
        """
        _db = SessionLocal()
        try:
            solicitud = (
                _db.query(Solicitud).filter(Solicitud.id == solicitud_id).first()
            )
            titulo = (solicitud.titulo if solicitud else None) or "tu pedido"

            destinatarios = (
                (
                    _db.query(Cliente.usuario_id)
                    .filter(Cliente.id == cliente_id)
                    .scalar(),
                    "Pasó el tiempo para pagar. Tu pedido volvió a recibir ofertas.",
                ),
                (
                    _db.query(Proveedor.usuario_id)
                    .filter(Proveedor.id == proveedor_id)
                    .scalar(),
                    "El cliente no completó el pago a tiempo. Tu oferta volvió a estar activa.",
                ),
            )

            for usuario_id, detalle in destinatarios:
                if not usuario_id:
                    continue
                message = parse_message(
                    NotificationTypeEnum.RESERVATION_EXPIRED,
                    {
                        "titulo": titulo,
                        "detalle": detalle,
                        "solicitud_id": str(solicitud_id),
                        "offer_id": str(oferta_id),
                    },
                )
                NotificacionService().save_safe(
                    usuario_id=usuario_id,
                    title=message["title"],
                    body=message["body"],
                    notif_type=TipoNotificacion.RESERVATION_EXPIRED.value,
                    data=message["data"],
                )
                self.send_to_user(_db, usuario_id, message)
        except Exception as exc:
            logger.warning("reservation_expired_notify error: %s", exc)
        finally:
            _db.close()

    def _task_offer_accepted_to_provider(
        self,
        oferta_id: int,
        proveedor_id: int,
        solicitud_id: int,
        total: str,
    ) -> None:
        _db = SessionLocal()
        try:
            usuario_id = (
                _db.query(Proveedor.usuario_id)
                .filter(Proveedor.id == proveedor_id)
                .scalar()
            )
            if not usuario_id:
                return
            solicitud = (
                _db.query(Solicitud).filter(Solicitud.id == solicitud_id).first()
            )
            titulo = (solicitud.titulo if solicitud else None) or "Tu solicitud"

            # Todavía no existe la Entrega (se crea al procesar la
            # transacción, un paso posterior a aceptar la oferta), pero la
            # oferta ya guardó qué modalidad de entrega eligió el cliente.
            oferta = _db.query(Oferta).filter(Oferta.id == oferta_id).first()
            metodo_label = (
                _tipo_entrega_oferta_label(oferta.tipo_entrega_seleccionado)
                if oferta
                else ""
            )
            cliente_name = ""
            if solicitud:
                cliente_name = _nombre_cliente(_db, solicitud.cliente_id, cliente_name)

            resumen = _build_resumen(cliente_name, total, metodo_label)
            message = parse_message(
                NotificationTypeEnum.OFFER_ACCEPTED,
                {
                    "titulo": titulo,
                    "total": total,
                    "resumen": resumen,
                    "solicitud_id": str(solicitud_id),
                    "offer_id": str(oferta_id),
                },
            )
            NotificacionService().save_safe(
                usuario_id=usuario_id,
                title=message["title"],
                body=message["body"],
                notif_type=TipoNotificacion.OFFER_ACCEPTED.value,
                data=message["data"],
            )
            self.send_to_user(_db, usuario_id, message)
        except Exception as exc:
            logger.warning("_task_offer_accepted_to_provider error: %s", exc)
        finally:
            _db.close()

    def _task_transaction_validated_to_client(
        self,
        cliente_id: int,
        transaccion_id: int,
        orden_id: int | None,
    ) -> None:
        _db = SessionLocal()
        try:
            cliente = _db.query(Cliente).filter(Cliente.id == cliente_id).first()
            if not cliente:
                return
            usuario_id = cliente.usuario_id
            oferta = (
                _db.query(Oferta).filter(Oferta.id == orden_id).first()
                if orden_id is not None
                else None
            )
            titulo = "Tu pedido"
            total = ""
            provider_name = "el proveedor"
            if oferta:
                if oferta.solicitud:
                    titulo = oferta.solicitud.titulo or "Tu pedido"
                raw = oferta.total_final if oferta.total_final is not None else oferta.total
                total = f"{float(raw):.2f}" if raw is not None else ""
                provider_name = (
                    _db.query(Proveedor.nombre_comercial)
                    .filter(Proveedor.id == oferta.proveedor_id)
                    .scalar()
                ) or "el proveedor"
            tx = _db.query(Transaccion).filter(Transaccion.id == transaccion_id).first()
            metodo_label = (
                _metodo_entrega_label(tx.entrega.metodo_entrega)
                if tx and tx.entrega
                else ""
            )
            resumen = _build_resumen(provider_name, total, metodo_label)
            message = parse_message(
                NotificationTypeEnum.TRANSACTION_VALIDATED,
                {
                    "titulo": titulo,
                    "total": total,
                    "provider_name": provider_name,
                    "resumen": resumen,
                    "transaccion_id": str(transaccion_id),
                    "solicitud_id": str(oferta.solicitud_id) if oferta else "",
                    "offer_id": str(oferta.id) if oferta else "",
                },
            )
            NotificacionService().save_safe(
                usuario_id=usuario_id,
                title=message["title"],
                body=message["body"],
                notif_type=TipoNotificacion.TRANSACTION_VALIDATED.value,
                data=message["data"],
            )
            _publicar_push(_db, usuario_id, message)
        except Exception as exc:
            logger.warning("_task_transaction_validated_to_client error: %s", exc)
        finally:
            _db.close()

    @staticmethod
    def _task_transaction_rejected_to_client(
        cliente_id: int,
        transaccion_id: int,
        orden_id: int | None,
        detalle: str = "",
    ) -> None:
        _db = SessionLocal()
        try:
            cliente = _db.query(Cliente).filter(Cliente.id == cliente_id).first()
            if not cliente:
                return
            usuario_id = cliente.usuario_id
            oferta = (
                _db.query(Oferta).filter(Oferta.id == orden_id).first()
                if orden_id is not None
                else None
            )
            titulo = "Tu pedido"
            total = ""
            provider_name = ""
            if oferta:
                if oferta.solicitud:
                    titulo = oferta.solicitud.titulo or "Tu pedido"
                raw = oferta.total_final if oferta.total_final is not None else oferta.total
                total = f"{float(raw):.2f}" if raw is not None else ""
                provider_name = (
                    _db.query(Proveedor.nombre_comercial)
                    .filter(Proveedor.id == oferta.proveedor_id)
                    .scalar()
                ) or ""
            tx = _db.query(Transaccion).filter(Transaccion.id == transaccion_id).first()
            metodo_label = (
                _metodo_entrega_label(tx.entrega.metodo_entrega)
                if tx and tx.entrega
                else ""
            )
            resumen = _build_resumen(provider_name, total, metodo_label)
            message = parse_message(
                NotificationTypeEnum.TRANSACTION_REJECTED,
                {
                    "titulo": titulo,
                    "total": total,
                    "resumen": resumen,
                    # Sin motivo cae al texto anterior: sigue siendo mejor que
                    # dejar el cuerpo vacío si algún caller viejo no lo manda.
                    "detalle": detalle
                    or f"{resumen} — no se pudo validar, puedes volver a intentarlo",
                    "transaccion_id": str(transaccion_id),
                    "solicitud_id": str(oferta.solicitud_id) if oferta else "",
                    "offer_id": str(oferta.id) if oferta else "",
                },
            )
            NotificacionService().save_safe(
                usuario_id=usuario_id,
                title=message["title"],
                body=message["body"],
                notif_type=TipoNotificacion.TRANSACTION_REJECTED.value,
                data=message["data"],
            )
            _publicar_push(_db, usuario_id, message)
        except Exception as exc:
            logger.warning("_task_transaction_rejected_to_client error: %s", exc)
        finally:
            _db.close()

    def _task_order_confirmed_to_client(
        self,
        cliente_id: int,
        transaccion_id: int,
        orden_id: int | None,
    ) -> None:
        _db = SessionLocal()
        try:
            cliente = _db.query(Cliente).filter(Cliente.id == cliente_id).first()
            if not cliente:
                return
            usuario_id = cliente.usuario_id
            oferta = (
                _db.query(Oferta).filter(Oferta.id == orden_id).first()
                if orden_id is not None
                else None
            )
            titulo = "Tu pedido"
            total = ""
            provider_name = "el negocio"
            if oferta:
                if oferta.solicitud:
                    titulo = oferta.solicitud.titulo or "Tu pedido"
                raw = oferta.total_final if oferta.total_final is not None else oferta.total
                total = f"{float(raw):.2f}" if raw is not None else ""
                provider_name = (
                    _db.query(Proveedor.nombre_comercial)
                    .filter(Proveedor.id == oferta.proveedor_id)
                    .scalar()
                ) or "el negocio"
            tx = _db.query(Transaccion).filter(Transaccion.id == transaccion_id).first()
            metodo_label = (
                _metodo_entrega_label(tx.entrega.metodo_entrega)
                if tx and tx.entrega
                else ""
            )
            resumen = _build_resumen(provider_name, total, metodo_label)
            message = parse_message(
                NotificationTypeEnum.ORDER_CONFIRMED,
                {
                    "titulo": titulo,
                    "total": total,
                    "provider_name": provider_name,
                    "resumen": resumen,
                    "transaccion_id": str(transaccion_id),
                    "solicitud_id": str(oferta.solicitud_id) if oferta else "",
                    "offer_id": str(oferta.id) if oferta else "",
                },
            )
            NotificacionService().save_safe(
                usuario_id=usuario_id,
                title=message["title"],
                body=message["body"],
                notif_type=TipoNotificacion.ORDER_CONFIRMED.value,
                data=message["data"],
            )
            _publicar_push(_db, usuario_id, message)
        except Exception as exc:
            logger.warning("_task_order_confirmed_to_client error: %s", exc)
        finally:
            _db.close()

    def _task_payment_submitted_to_client(
        self,
        cliente_id: int,
        transaccion_id: int,
        orden_id: int | None,
    ) -> None:
        _db = SessionLocal()
        try:
            cliente = _db.query(Cliente).filter(Cliente.id == cliente_id).first()
            if not cliente:
                return
            usuario_id = cliente.usuario_id
            oferta = (
                _db.query(Oferta).filter(Oferta.id == orden_id).first()
                if orden_id is not None
                else None
            )
            titulo = "Tu pedido"
            provider_name = "el negocio"
            if oferta:
                if oferta.solicitud:
                    titulo = oferta.solicitud.titulo or "Tu pedido"
                provider_name = (
                    _db.query(Proveedor.nombre_comercial)
                    .filter(Proveedor.id == oferta.proveedor_id)
                    .scalar()
                ) or "el negocio"
            message = parse_message(
                NotificationTypeEnum.PAYMENT_SUBMITTED,
                {
                    "titulo": titulo,
                    "provider_name": provider_name,
                    "transaccion_id": str(transaccion_id),
                    "solicitud_id": str(oferta.solicitud_id) if oferta else "",
                    "offer_id": str(oferta.id) if oferta else "",
                },
            )
            NotificacionService().save_safe(
                usuario_id=usuario_id,
                title=message["title"],
                body=message["body"],
                notif_type=TipoNotificacion.PAYMENT_SUBMITTED.value,
                data=message["data"],
            )
            _publicar_push(_db, usuario_id, message)
        except Exception as exc:
            logger.warning("_task_payment_submitted_to_client error: %s", exc)
        finally:
            _db.close()

    def _task_delivery_confirmed_to_provider(
        self,
        proveedor_id: int,
        transaccion_id: int,
        orden_id: int | None,
        cliente_id: int | None = None,
    ) -> None:
        _db = SessionLocal()
        try:
            usuario_id = (
                _db.query(Proveedor.usuario_id)
                .filter(Proveedor.id == proveedor_id)
                .scalar()
            )
            if not usuario_id:
                return
            oferta = (
                _db.query(Oferta).filter(Oferta.id == orden_id).first()
                if orden_id is not None
                else None
            )
            titulo = ""
            total = ""
            if oferta:
                if oferta.solicitud:
                    titulo = oferta.solicitud.titulo or "Tu pedido"
                raw = oferta.total_final if oferta.total_final is not None else oferta.total
                total = f"{float(raw):.2f}" if raw is not None else ""

            # Nombre del cliente para que la pantalla de calificación no
            # arranque con el header en blanco (mismo criterio que usa
            # low_rating_to_provider_notify).
            cliente_name = ""
            if cliente_id is not None:
                cliente_name = _nombre_cliente(_db, cliente_id, cliente_name)

            tx = _db.query(Transaccion).filter(Transaccion.id == transaccion_id).first()
            metodo_label = (
                _metodo_entrega_label(tx.entrega.metodo_entrega)
                if tx and tx.entrega
                else ""
            )
            resumen = _build_resumen(cliente_name, total, metodo_label)
            message = parse_message(
                NotificationTypeEnum.DELIVERY_CONFIRMED,
                {
                    "titulo": titulo,
                    "total": total,
                    "cliente_name": cliente_name,
                    "resumen": resumen,
                    "transaccion_id": str(transaccion_id),
                    "offer_id": str(orden_id) if orden_id is not None else "",
                },
            )
            NotificacionService().save_safe(
                usuario_id=usuario_id,
                title=message["title"],
                body=message["body"],
                notif_type=TipoNotificacion.DELIVERY_CONFIRMED.value,
                data=message["data"],
            )
            _publicar_push(_db, usuario_id, message)
        except Exception as exc:
            logger.warning("_task_delivery_confirmed_to_provider error: %s", exc)
        finally:
            _db.close()

    def _task_delivery_status_updated_to_client(
        self,
        cliente_id: int,
        transaccion_id: int,
        orden_id: int | None,
        estado_mensaje: str,
        estado_entrega: str,
    ) -> None:
        _db = SessionLocal()
        try:
            cliente = _db.query(Cliente).filter(Cliente.id == cliente_id).first()
            if not cliente:
                return
            usuario_id = cliente.usuario_id
            oferta = (
                _db.query(Oferta).filter(Oferta.id == orden_id).first()
                if orden_id is not None
                else None
            )
            titulo = ""
            total = ""
            provider_name = ""
            if oferta:
                if oferta.solicitud:
                    titulo = oferta.solicitud.titulo or "Tu pedido"
                raw = oferta.total_final if oferta.total_final is not None else oferta.total
                total = f"{float(raw):.2f}" if raw is not None else ""
                provider_name = (
                    _db.query(Proveedor.nombre_comercial)
                    .filter(Proveedor.id == oferta.proveedor_id)
                    .scalar()
                ) or ""
            tx = _db.query(Transaccion).filter(Transaccion.id == transaccion_id).first()
            metodo_label = (
                _metodo_entrega_label(tx.entrega.metodo_entrega)
                if tx and tx.entrega
                else ""
            )
            resumen = _build_resumen(provider_name, total, metodo_label)
            message = parse_message(
                NotificationTypeEnum.DELIVERY_STATUS_UPDATED,
                {
                    "titulo": titulo,
                    "resumen": resumen,
                    "estado_mensaje": estado_mensaje,
                    "transaccion_id": str(transaccion_id),
                    "offer_id": str(orden_id) if orden_id is not None else "",
                    "estado_entrega": estado_entrega,
                },
            )
            NotificacionService().save_safe(
                usuario_id=usuario_id,
                title=message["title"],
                body=message["body"],
                notif_type=TipoNotificacion.DELIVERY_STATUS_UPDATED.value,
                data=message["data"],
            )
            _publicar_push(_db, usuario_id, message)
        except Exception as exc:
            logger.warning("_task_delivery_status_updated_to_client error: %s", exc)
        finally:
            _db.close()

    def _task_identity_solicitud_approved_to_client(
        self,
        cliente_id: int,
        solicitud_id: int,
    ) -> None:
        _db = SessionLocal()
        try:
            cliente = _db.query(Cliente).filter(Cliente.id == cliente_id).first()
            if not cliente:
                return
            usuario_id = cliente.usuario_id
            message = parse_message(NotificationTypeEnum.IDENTITY_APPROVED, {})
            NotificacionService().save_safe(
                usuario_id=usuario_id,
                title=message["title"],
                body=message["body"],
                notif_type=TipoNotificacion.IDENTITY_APPROVED.value,
                data=message["data"],
            )
            self.send_to_user(_db, usuario_id, message)
        except Exception as exc:
            logger.warning("_task_identity_solicitud_approved_to_client error: %s", exc)
        finally:
            _db.close()

    def _task_identity_solicitud_rejected_to_client(
        self,
        cliente_id: int,
        solicitud_id: int,
        motivo: str,
    ) -> None:
        _db = SessionLocal()
        try:
            cliente = _db.query(Cliente).filter(Cliente.id == cliente_id).first()
            if not cliente:
                return
            usuario_id = cliente.usuario_id
            message = parse_message(NotificationTypeEnum.IDENTITY_REJECTED, {"motivo": motivo})
            NotificacionService().save_safe(
                usuario_id=usuario_id,
                title=message["title"],
                body=message["body"],
                notif_type=TipoNotificacion.IDENTITY_REJECTED.value,
                data=message["data"],
            )
            self.send_to_user(_db, usuario_id, message)
        except Exception as exc:
            logger.warning("_task_identity_solicitud_rejected_to_client error: %s", exc)
        finally:
            _db.close()

    def _task_identity_solicitud_approved_to_provider(
        self,
        proveedor_id: int,
        solicitud_id: int,
        es_cuenta: bool,
    ) -> None:
        _db = SessionLocal()
        try:
            proveedor = _db.query(Proveedor).filter(Proveedor.id == proveedor_id).first()
            if not proveedor:
                return
            usuario_id = proveedor.usuario_id
            tipo = (
                NotificationTypeEnum.PROVIDER_ACCOUNT_APPROVED
                if es_cuenta
                else NotificationTypeEnum.PROVIDER_IDENTITY_APPROVED
            )
            message = parse_message(tipo, {})
            NotificacionService().save_safe(
                usuario_id=usuario_id,
                title=message["title"],
                body=message["body"],
                notif_type=tipo.value,
                data=message["data"],
            )
            self.send_to_user(_db, usuario_id, message)
        except Exception as exc:
            logger.warning("_task_identity_solicitud_approved_to_provider error: %s", exc)
        finally:
            _db.close()

    def _task_identity_solicitud_rejected_to_provider(
        self,
        proveedor_id: int,
        solicitud_id: int,
        motivo: str,
        es_cuenta: bool,
    ) -> None:
        _db = SessionLocal()
        try:
            proveedor = _db.query(Proveedor).filter(Proveedor.id == proveedor_id).first()
            if not proveedor:
                return
            usuario_id = proveedor.usuario_id
            tipo = (
                NotificationTypeEnum.PROVIDER_ACCOUNT_REJECTED
                if es_cuenta
                else NotificationTypeEnum.PROVIDER_IDENTITY_REJECTED
            )
            message = parse_message(tipo, {"motivo": motivo})
            NotificacionService().save_safe(
                usuario_id=usuario_id,
                title=message["title"],
                body=message["body"],
                notif_type=tipo.value,
                data=message["data"],
            )
            self.send_to_user(_db, usuario_id, message)
        except Exception as exc:
            logger.warning("_task_identity_solicitud_rejected_to_provider error: %s", exc)
        finally:
            _db.close()

    def _task_offer_retracted_to_provider(self, oferta_id: int) -> None:
        _db = SessionLocal()
        try:
            oferta = _db.query(Oferta).filter(Oferta.id == oferta_id).first()
            if not oferta or not oferta.proveedor:
                return
            usuario_id = oferta.proveedor.usuario_id
            message = parse_message(
                NotificationTypeEnum.OFFER_RETRACTED,
                {"solicitud_id": oferta.solicitud_id, "offer_id": oferta.id},
            )
            NotificacionService().save_safe(
                usuario_id=usuario_id,
                title=message["title"],
                body=message["body"],
                notif_type=TipoNotificacion.OFFER_RETRACTED.value,
                data=message["data"],
            )
            self.send_to_user(_db, usuario_id, message)
        except Exception as exc:
            logger.warning("_task_offer_retracted_to_provider error: %s", exc)
        finally:
            _db.close()

    def _task_offer_cancelled_request_closed_to_provider(self, oferta_id: int) -> None:
        """El pedido de esta oferta ACTIVO se cerró (cancelado por el
        cliente o expirado) -- ver RequestService.close_request /
        close_expired_requests, que cancelan en cascada las ofertas
        huérfanas para que accept_offer no pueda resucitar un pedido
        cerrado."""
        _db = SessionLocal()
        try:
            oferta = _db.query(Oferta).filter(Oferta.id == oferta_id).first()
            if not oferta or not oferta.proveedor:
                return
            usuario_id = oferta.proveedor.usuario_id
            message = parse_message(
                NotificationTypeEnum.OFFER_CANCELLED_REQUEST_CLOSED,
                {"solicitud_id": oferta.solicitud_id, "offer_id": oferta.id},
            )
            NotificacionService().save_safe(
                usuario_id=usuario_id,
                title=message["title"],
                body=message["body"],
                notif_type=TipoNotificacion.OFFER_CANCELLED_REQUEST_CLOSED.value,
                data=message["data"],
            )
            self.send_to_user(_db, usuario_id, message)
        except Exception as exc:
            logger.warning(
                "_task_offer_cancelled_request_closed_to_provider error: %s", exc
            )
        finally:
            _db.close()

    def transfer_proposed_notify(
        self,
        solicitud_id: int,
        traspaso_id: int,
        destinatario_usuario_ids: list[int],
        origen_local_nombre: str,
    ) -> None:
        """Fase 4 / HU-2c: corre sincrónicamente -- el job de escalamiento
        (sin `BackgroundTasks`) también dispara esta notificación cuando el
        traspaso avanza solo al siguiente eslabón."""
        if not destinatario_usuario_ids:
            return
        _db = SessionLocal()
        try:
            solicitud = _db.query(Solicitud).filter(Solicitud.id == solicitud_id).first()
            solicitud_titulo = solicitud.titulo if solicitud else "un pedido"
            message = parse_message(
                NotificationTypeEnum.TRANSFER_PROPOSED,
                {
                    "solicitud_id": solicitud_id,
                    "traspaso_id": traspaso_id,
                    "solicitud_titulo": solicitud_titulo,
                    "origen_local_nombre": origen_local_nombre,
                },
            )
            for usuario_id in destinatario_usuario_ids:
                NotificacionService().save_safe(
                    usuario_id=usuario_id,
                    title=message["title"],
                    body=message["body"],
                    notif_type=TipoNotificacion.TRANSFER_PROPOSED.value,
                    data=message["data"],
                )
            self.send_to_users(_db, destinatario_usuario_ids, message)
        except Exception as exc:
            logger.warning("transfer_proposed_notify error: %s", exc)
        finally:
            _db.close()

    def transfer_resolved_notify(
        self,
        solicitud_id: int,
        traspaso_id: int,
        destinatario_usuario_ids: list[int],
        resultado_titulo: str,
    ) -> None:
        """Avisa a la red de origen que su traspaso fue aceptado o
        declinado."""
        if not destinatario_usuario_ids:
            return
        _db = SessionLocal()
        try:
            solicitud = _db.query(Solicitud).filter(Solicitud.id == solicitud_id).first()
            solicitud_titulo = solicitud.titulo if solicitud else "un pedido"
            message = parse_message(
                NotificationTypeEnum.TRANSFER_RESOLVED,
                {
                    "solicitud_id": solicitud_id,
                    "traspaso_id": traspaso_id,
                    "solicitud_titulo": solicitud_titulo,
                    "resultado_titulo": resultado_titulo,
                },
            )
            for usuario_id in destinatario_usuario_ids:
                NotificacionService().save_safe(
                    usuario_id=usuario_id,
                    title=message["title"],
                    body=message["body"],
                    notif_type=TipoNotificacion.TRANSFER_RESOLVED.value,
                    data=message["data"],
                )
            self.send_to_users(_db, destinatario_usuario_ids, message)
        except Exception as exc:
            logger.warning("transfer_resolved_notify error: %s", exc)
        finally:
            _db.close()

    def transfer_unattended_notify(
        self,
        solicitud_id: int,
        destinatario_usuario_ids: list[int],
    ) -> None:
        """La cadena completa se agotó sin ningún ack (Brecha 8) -- nunca
        queda en limbo silencioso, la matriz se entera de que requiere
        intervención manual directa."""
        if not destinatario_usuario_ids:
            return
        _db = SessionLocal()
        try:
            solicitud = _db.query(Solicitud).filter(Solicitud.id == solicitud_id).first()
            solicitud_titulo = solicitud.titulo if solicitud else "un pedido"
            message = parse_message(
                NotificationTypeEnum.TRANSFER_UNATTENDED,
                {"solicitud_id": solicitud_id, "solicitud_titulo": solicitud_titulo},
            )
            for usuario_id in destinatario_usuario_ids:
                NotificacionService().save_safe(
                    usuario_id=usuario_id,
                    title=message["title"],
                    body=message["body"],
                    notif_type=TipoNotificacion.TRANSFER_UNATTENDED.value,
                    data=message["data"],
                )
            self.send_to_users(_db, destinatario_usuario_ids, message)
        except Exception as exc:
            logger.warning("transfer_unattended_notify error: %s", exc)
        finally:
            _db.close()

    def _task_internal_note_added(
        self,
        solicitud_id: int,
        destinatario_usuario_ids: list[int],
        autor_nombre: str,
        mensaje: str,
    ) -> None:
        _db = SessionLocal()
        try:
            if not destinatario_usuario_ids:
                return
            solicitud = _db.query(Solicitud).filter(Solicitud.id == solicitud_id).first()
            solicitud_titulo = solicitud.titulo if solicitud else "un pedido"
            mensaje_preview = mensaje if len(mensaje) <= 120 else f"{mensaje[:117]}..."
            message = parse_message(
                NotificationTypeEnum.INTERNAL_NOTE_ADDED,
                {
                    "solicitud_id": solicitud_id,
                    "solicitud_titulo": solicitud_titulo,
                    "autor_nombre": autor_nombre,
                    "mensaje_preview": mensaje_preview,
                },
            )
            for usuario_id in destinatario_usuario_ids:
                NotificacionService().save_safe(
                    usuario_id=usuario_id,
                    title=message["title"],
                    body=message["body"],
                    notif_type=TipoNotificacion.INTERNAL_NOTE_ADDED.value,
                    data=message["data"],
                )
            self.send_to_users(_db, destinatario_usuario_ids, message)
        except Exception as exc:
            logger.warning("_task_internal_note_added error: %s", exc)
        finally:
            _db.close()

    def _task_new_payment_voucher_to_provider(
        self,
        proveedor_id: int,
        transaccion_id: int,
        total: str,
    ) -> None:
        _db = SessionLocal()
        try:
            usuario_id = (
                _db.query(Proveedor.usuario_id)
                .filter(Proveedor.id == proveedor_id)
                .scalar()
            )
            if not usuario_id:
                return

            tx = _db.query(Transaccion).filter(Transaccion.id == transaccion_id).first()
            cliente_name = "Un cliente"
            titulo = "Pedido"

            if tx:
                cliente_name = _nombre_cliente(_db, tx.cliente_id, cliente_name)

                if tx.orden_id:
                    oferta = _db.query(Oferta).filter(Oferta.id == tx.orden_id).first()
                    if oferta:
                        sol = _db.query(Solicitud).filter(Solicitud.id == oferta.solicitud_id).first()
                        if sol and sol.titulo:
                            titulo = sol.titulo

            metodo_label = (
                _metodo_entrega_label(tx.entrega.metodo_entrega)
                if tx and tx.entrega
                else ""
            )
            resumen = _build_resumen(cliente_name, total, metodo_label)
            message = parse_message(
                NotificationTypeEnum.NEW_PAYMENT_VOUCHER,
                {
                    "total": total,
                    "transaccion_id": str(transaccion_id),
                    "cliente_name": cliente_name,
                    "resumen": resumen,
                    "titulo": titulo,
                },
            )
            NotificacionService().save_safe(
                usuario_id=usuario_id,
                title=message["title"],
                body=message["body"],
                notif_type=TipoNotificacion.NEW_PAYMENT_VOUCHER.value,
                data=message["data"],
            )
            _publicar_push(_db, usuario_id, message)
        except Exception:
            logger.exception(
                "_task_new_payment_voucher_to_provider FAILED | "
                "proveedor_id=%s transaccion_id=%s",
                proveedor_id,
                transaccion_id,
            )
        finally:
            _db.close()

    def _task_new_local_payment_to_provider(
        self,
        proveedor_id: int,
        transaccion_id: int,
        total: str,
    ) -> None:
        _db = SessionLocal()
        try:
            usuario_id = (
                _db.query(Proveedor.usuario_id)
                .filter(Proveedor.id == proveedor_id)
                .scalar()
            )
            if not usuario_id:
                return

            tx = _db.query(Transaccion).filter(Transaccion.id == transaccion_id).first()
            cliente_name = "Un cliente"
            titulo = "Pedido"

            if tx:
                cliente_name = _nombre_cliente(_db, tx.cliente_id, cliente_name)

                if tx.orden_id:
                    oferta = _db.query(Oferta).filter(Oferta.id == tx.orden_id).first()
                    if oferta:
                        sol = _db.query(Solicitud).filter(Solicitud.id == oferta.solicitud_id).first()
                        if sol and sol.titulo:
                            titulo = sol.titulo

            metodo_label = (
                _metodo_entrega_label(tx.entrega.metodo_entrega)
                if tx and tx.entrega
                else ""
            )
            resumen = _build_resumen(cliente_name, total, metodo_label)
            message = parse_message(
                NotificationTypeEnum.NEW_LOCAL_PAYMENT_ORDER,
                {
                    "total": total,
                    "transaccion_id": str(transaccion_id),
                    "cliente_name": cliente_name,
                    "resumen": resumen,
                    "titulo": titulo,
                },
            )
            NotificacionService().save_safe(
                usuario_id=usuario_id,
                title=message["title"],
                body=message["body"],
                notif_type=TipoNotificacion.NEW_LOCAL_PAYMENT_ORDER.value,
                data=message["data"],
            )
            _publicar_push(_db, usuario_id, message)
        except Exception:
            logger.exception(
                "_task_new_local_payment_to_provider FAILED | "
                "proveedor_id=%s transaccion_id=%s",
                proveedor_id,
                transaccion_id,
            )
        finally:
            _db.close()

    def _task_low_rating_to_provider(
        self,
        proveedor_usuario_id: int,
        transaccion_id: int,
        puntuacion: int,
        comentario: str | None,
    ) -> None:
        _db = SessionLocal()
        try:
            from tdservice.app.models.Transaccion import Transaccion

            tx = _db.query(Transaccion).filter(Transaccion.id == transaccion_id).first()
            cliente_name = "Un cliente"
            titulo = "Pedido"

            if tx:
                cliente_name = _nombre_cliente(_db, tx.cliente_id, cliente_name)

                if tx.orden_id:
                    oferta = _db.query(Oferta).filter(Oferta.id == tx.orden_id).first()
                    if oferta:
                        sol = _db.query(Solicitud).filter(Solicitud.id == oferta.solicitud_id).first()
                        if sol and sol.titulo:
                            titulo = sol.titulo

            detalle = f'"{comentario.strip()}"' if comentario and comentario.strip() else "Sin comentario adicional."

            message = parse_message(
                NotificationTypeEnum.LOW_RATING_RECEIVED,
                {
                    "cliente_name": cliente_name,
                    "titulo": titulo,
                    "transaccion_id": str(transaccion_id),
                    "puntuacion": str(puntuacion),
                    "detalle": detalle,
                },
            )
            NotificacionService().save_safe(
                usuario_id=proveedor_usuario_id,
                title=message["title"],
                body=message["body"],
                notif_type=TipoNotificacion.LOW_RATING_RECEIVED.value,
                data=message["data"],
            )
            self.send_to_user(_db, proveedor_usuario_id, message)
        except Exception:
            logger.exception(
                "_task_low_rating_to_provider FAILED | "
                "proveedor_usuario_id=%s transaccion_id=%s",
                proveedor_usuario_id,
                transaccion_id,
            )
        finally:
            _db.close()


def get_notification_service() -> INotificationService:
    return NotificationService()
