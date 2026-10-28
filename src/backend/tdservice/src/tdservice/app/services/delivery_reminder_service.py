import logging
import os
from dataclasses import dataclass
from datetime import datetime, timedelta

from sqlalchemy.orm import Session

from tdservice.app.models.Cliente import Cliente
from tdservice.app.models.Entrega import Entrega
from tdservice.app.models.enums import EstadoEntregaEnum, EstadoTransaccionEnum
from tdservice.app.models.Oferta import Oferta
from tdservice.app.models.Proveedor import Proveedor
from tdservice.app.models.RecordatorioEntrega import (
    DestinatarioRecordatorio,
    RecordatorioEntrega,
    TipoRecordatorioEntrega,
)
from tdservice.app.models.Solicitud import Solicitud
from tdservice.app.models.Transaccion import Transaccion
from tdservice.app.models.Usuario import Usuario
from tdservice.app.services.interfaces.delivery_reminder_service import (
    IDeliveryReminderService,
)
from tdservice.app.services.notification_fcm_service import NotificationService

logger = logging.getLogger("tdservice.delivery_reminders")


def _read_int_env(name: str, default: int, min_value: int = 0) -> int:
    raw = os.getenv(name)
    if raw in (None, ""):
        return default
    try:
        value = int(raw)
    except ValueError:
        logger.warning("invalid_int_env name=%s value=%s using_default=%s", name, raw, default)
        return default
    return max(value, min_value)


def _read_bool_env(name: str, default: bool) -> bool:
    raw = os.getenv(name)
    if raw in (None, ""):
        return default
    return raw.strip().lower() in {"1", "true", "t", "yes", "y", "on"}


@dataclass(frozen=True)
class DeliveryReminderConfig:
    worker_interval_seconds: int
    batch_size: int
    client_enabled: bool
    provider_enabled: bool
    client_pickup_first_delay_hours: int
    client_pickup_repeat_hours: int
    client_home_repeat_hours: int
    client_home_extra_grace_minutes: int
    provider_first_delay_hours: int
    provider_repeat_hours: int

    @classmethod
    def from_env(cls) -> "DeliveryReminderConfig":
        return cls(
            worker_interval_seconds=_read_int_env(
                "DELIVERY_REMINDER_WORKER_INTERVAL_SECONDS", 900, min_value=30
            ),
            batch_size=_read_int_env("DELIVERY_REMINDER_BATCH_SIZE", 250, min_value=1),
            client_enabled=_read_bool_env("DELIVERY_REMINDERS_CLIENT_ENABLED", True),
            provider_enabled=_read_bool_env("DELIVERY_REMINDERS_PROVIDER_ENABLED", True),
            client_pickup_first_delay_hours=_read_int_env(
                "DELIVERY_REMINDER_CLIENT_PICKUP_FIRST_DELAY_HOURS", 24, min_value=0
            ),
            client_pickup_repeat_hours=_read_int_env(
                "DELIVERY_REMINDER_CLIENT_PICKUP_REPEAT_HOURS", 24, min_value=0
            ),
            client_home_repeat_hours=_read_int_env(
                "DELIVERY_REMINDER_CLIENT_HOME_REPEAT_HOURS", 24, min_value=0
            ),
            client_home_extra_grace_minutes=_read_int_env(
                "DELIVERY_REMINDER_CLIENT_HOME_EXTRA_GRACE_MINUTES", 0, min_value=0
            ),
            provider_first_delay_hours=_read_int_env(
                "DELIVERY_REMINDER_PROVIDER_FIRST_DELAY_HOURS", 1, min_value=0
            ),
            provider_repeat_hours=_read_int_env(
                "DELIVERY_REMINDER_PROVIDER_REPEAT_HOURS", 24, min_value=0
            ),
        )


@dataclass(frozen=True)
class ReminderWindow:
    should_send: bool
    window_start: datetime | None = None
    window_end: datetime | None = None


class DeliveryReminderService(IDeliveryReminderService):
    def get_runtime_config(self, ) -> DeliveryReminderConfig:
        return DeliveryReminderConfig.from_env()

    def process_due_reminders(
        self,
        db: Session,
        now: datetime | None = None,
        config: DeliveryReminderConfig | None = None,
    ) -> dict:
        now = now or datetime.now()
        config = config or DeliveryReminderConfig.from_env()

        result = {
            "client_candidates": 0,
            "client_sent": 0,
            "provider_candidates": 0,
            "provider_sent": 0,
        }

        if config.client_enabled:
            c_candidates, c_sent = self._process_client_reminders(
                db, now, config
            )
            result["client_candidates"] = c_candidates
            result["client_sent"] = c_sent

        if config.provider_enabled:
            p_candidates, p_sent = self._process_provider_reminders(
                db, now, config
            )
            result["provider_candidates"] = p_candidates
            result["provider_sent"] = p_sent

        return result

    def _process_client_reminders(
        self,
        db: Session,
        now: datetime,
        config: DeliveryReminderConfig,
    ) -> tuple[int, int]:
        rows = (
            db.query(Entrega, Transaccion, Oferta, Solicitud, Usuario)
            .join(Transaccion, Entrega.transaccion_id == Transaccion.id)
            .join(Cliente, Cliente.id == Transaccion.cliente_id)
            .join(Usuario, Usuario.id == Cliente.usuario_id)
            .outerjoin(Oferta, Oferta.id == Transaccion.orden_id)
            .outerjoin(Solicitud, Solicitud.id == Oferta.solicitud_id)
            .filter(
                Entrega.estado_entrega.in_(
                    [EstadoEntregaEnum.LISTO_PARA_RETIRO, EstadoEntregaEnum.EN_CAMINO]
                ),
                Transaccion.estado != EstadoTransaccionEnum.CANCELADO,
            )
            .order_by(Entrega.id.asc())
            .limit(config.batch_size)
            .all()
        )

        sent = 0
        for entrega, transaccion, oferta, solicitud, usuario in rows:
            if not usuario.recordatorios_cliente_activos:
                continue

            titulo = (
                solicitud.titulo
                if solicitud is not None and solicitud.titulo
                else f"Pedido #{transaccion.id}"
            )
            estado_entrega = entrega.estado_entrega.value

            if entrega.estado_entrega == EstadoEntregaEnum.LISTO_PARA_RETIRO:
                anchor = entrega.fecha_lista or entrega.updated_at or entrega.created_at
                first_delay = timedelta(hours=config.client_pickup_first_delay_hours)
                repeat_interval = self._hours_to_interval(
                    config.client_pickup_repeat_hours
                )
            else:
                if entrega.fecha_despacho is None:
                    continue
                estimated_minutes = 0
                if oferta is not None:
                    if oferta.tiempo_entrega_seleccionado_minutos is not None:
                        estimated_minutes = oferta.tiempo_entrega_seleccionado_minutos
                    elif oferta.tiempo_envio_domicilio_minutos is not None:
                        estimated_minutes = oferta.tiempo_envio_domicilio_minutos
                first_delay = timedelta(
                    minutes=max(
                        0,
                        estimated_minutes + config.client_home_extra_grace_minutes,
                    )
                )
                repeat_interval = self._hours_to_interval(
                    config.client_home_repeat_hours
                )
                anchor = entrega.fecha_despacho

            window = self._compute_window(
                now=now,
                anchor=anchor,
                first_delay=first_delay,
                repeat_interval=repeat_interval,
                last_sent=entrega.fecha_recordatorio_enviado,
            )
            if not window.should_send or window.window_start is None:
                continue

            if self._history_exists(
                db,
                entrega_id=entrega.id,
                destinatario=DestinatarioRecordatorio.CLIENTE.value,
                tipo_recordatorio=(
                    TipoRecordatorioEntrega.DELIVERY_CONFIRMATION_REMINDER_CLIENT.value
                ),
                window_start=window.window_start,
            ):
                continue

            try:
                # Excepción deliberada al patrón de event_bus.publish (ver
                # TICKET-9/10): este caller necesita el dict de vuelta
                # (title/body/data) para su propio RecordatorioEntrega de
                # auditoría -- publish() es fire-and-forget y no devuelve
                # nada, así que no puede reemplazar esta llamada directa.
                message = NotificationService().delivery_confirmation_reminder_to_client(
                    db=db,
                    usuario_id=usuario.id,
                    transaccion_id=transaccion.id,
                    titulo=titulo,
                    estado_entrega=estado_entrega,
                )
                entrega.recordatorio_enviado = True
                entrega.fecha_recordatorio_enviado = now
                db.add(
                    RecordatorioEntrega(
                        entrega_id=entrega.id,
                        transaccion_id=transaccion.id,
                        usuario_id=usuario.id,
                        destinatario=DestinatarioRecordatorio.CLIENTE.value,
                        tipo_recordatorio=(
                            TipoRecordatorioEntrega.DELIVERY_CONFIRMATION_REMINDER_CLIENT.value
                        ),
                        metodo_entrega=(
                            entrega.metodo_entrega.value
                            if entrega.metodo_entrega is not None
                            else None
                        ),
                        estado_entrega=estado_entrega,
                        ventana_inicio=window.window_start,
                        ventana_fin=window.window_end,
                        title=message["title"],
                        body=message["body"],
                        payload=message.get("data"),
                    )
                )
                db.commit()
                sent += 1
            except Exception as exc:
                db.rollback()
                logger.warning(
                    "delivery_client_reminder_failed entrega_id=%s transaccion_id=%s error=%s",
                    entrega.id,
                    transaccion.id,
                    exc,
                )

        return len(rows), sent

    def _process_provider_reminders(
        self,
        db: Session,
        now: datetime,
        config: DeliveryReminderConfig,
    ) -> tuple[int, int]:
        rows = (
            db.query(Entrega, Transaccion, Oferta, Solicitud, Usuario)
            .join(Transaccion, Entrega.transaccion_id == Transaccion.id)
            .join(Proveedor, Proveedor.id == Transaccion.proveedor_id)
            .join(Usuario, Usuario.id == Proveedor.usuario_id)
            .outerjoin(Oferta, Oferta.id == Transaccion.orden_id)
            .outerjoin(Solicitud, Solicitud.id == Oferta.solicitud_id)
            .filter(
                Entrega.estado_entrega.in_(
                    [
                        EstadoEntregaEnum.PENDIENTE_PREPARACION,
                        EstadoEntregaEnum.EN_PREPARACION,
                    ]
                ),
                Transaccion.estado != EstadoTransaccionEnum.CANCELADO,
            )
            .order_by(Entrega.id.asc())
            .limit(config.batch_size)
            .all()
        )

        sent = 0
        for entrega, transaccion, oferta, solicitud, usuario in rows:
            if not usuario.recordatorios_proveedor_activos:
                continue

            if entrega.estado_entrega == EstadoEntregaEnum.PENDIENTE_PREPARACION:
                anchor = entrega.created_at
            else:
                anchor = (
                    entrega.fecha_inicio_preparacion
                    or entrega.updated_at
                    or entrega.created_at
                )

            window = self._compute_window(
                now=now,
                anchor=anchor,
                first_delay=timedelta(hours=config.provider_first_delay_hours),
                repeat_interval=self._hours_to_interval(
                    config.provider_repeat_hours
                ),
                last_sent=entrega.fecha_recordatorio_proveedor_enviado,
            )
            if not window.should_send or window.window_start is None:
                continue

            if self._history_exists(
                db,
                entrega_id=entrega.id,
                destinatario=DestinatarioRecordatorio.PROVEEDOR.value,
                tipo_recordatorio=(
                    TipoRecordatorioEntrega.DELIVERY_PREPARATION_REMINDER_PROVIDER.value
                ),
                window_start=window.window_start,
            ):
                continue

            titulo = (
                solicitud.titulo
                if solicitud is not None and solicitud.titulo
                else f"Pedido #{transaccion.id}"
            )
            estado_entrega = entrega.estado_entrega.value

            try:
                # Misma excepción deliberada que arriba (ver TICKET-9/10).
                message = NotificationService().delivery_preparation_reminder_to_provider(
                    db=db,
                    usuario_id=usuario.id,
                    transaccion_id=transaccion.id,
                    titulo=titulo,
                    estado_entrega=estado_entrega,
                )
                entrega.recordatorio_proveedor_enviado = True
                entrega.fecha_recordatorio_proveedor_enviado = now
                db.add(
                    RecordatorioEntrega(
                        entrega_id=entrega.id,
                        transaccion_id=transaccion.id,
                        usuario_id=usuario.id,
                        destinatario=DestinatarioRecordatorio.PROVEEDOR.value,
                        tipo_recordatorio=(
                            TipoRecordatorioEntrega.DELIVERY_PREPARATION_REMINDER_PROVIDER.value
                        ),
                        metodo_entrega=(
                            entrega.metodo_entrega.value
                            if entrega.metodo_entrega is not None
                            else None
                        ),
                        estado_entrega=estado_entrega,
                        ventana_inicio=window.window_start,
                        ventana_fin=window.window_end,
                        title=message["title"],
                        body=message["body"],
                        payload=message.get("data"),
                    )
                )
                db.commit()
                sent += 1
            except Exception as exc:
                db.rollback()
                logger.warning(
                    "delivery_provider_reminder_failed entrega_id=%s transaccion_id=%s error=%s",
                    entrega.id,
                    transaccion.id,
                    exc,
                )

        return len(rows), sent

    def _history_exists(
        self,
        db: Session,
        *,
        entrega_id: int,
        destinatario: str,
        tipo_recordatorio: str,
        window_start: datetime,
    ) -> bool:
        return (
            db.query(RecordatorioEntrega.id)
            .filter(
                RecordatorioEntrega.entrega_id == entrega_id,
                RecordatorioEntrega.destinatario == destinatario,
                RecordatorioEntrega.tipo_recordatorio == tipo_recordatorio,
                RecordatorioEntrega.ventana_inicio == window_start,
            )
            .first()
            is not None
        )

    def _hours_to_interval(self, hours: int) -> timedelta | None:
        if hours <= 0:
            return None
        return timedelta(hours=hours)

    def _compute_window(
        self,
        *,
        now: datetime,
        anchor: datetime | None,
        first_delay: timedelta,
        repeat_interval: timedelta | None,
        last_sent: datetime | None,
    ) -> ReminderWindow:
        if anchor is None:
            return ReminderWindow(should_send=False)

        first_due_at = anchor + first_delay
        if now < first_due_at:
            return ReminderWindow(should_send=False)

        if repeat_interval is None:
            if last_sent is not None:
                return ReminderWindow(should_send=False)
            return ReminderWindow(should_send=True, window_start=first_due_at)

        repeat_seconds = repeat_interval.total_seconds()
        if repeat_seconds <= 0:
            if last_sent is not None:
                return ReminderWindow(should_send=False)
            return ReminderWindow(should_send=True, window_start=first_due_at)

        elapsed = now - first_due_at
        window_index = int(elapsed.total_seconds() // repeat_seconds)
        window_start = first_due_at + (repeat_interval * window_index)
        window_end = window_start + repeat_interval

        if last_sent is not None and last_sent >= window_start:
            return ReminderWindow(should_send=False)

        return ReminderWindow(
            should_send=True,
            window_start=window_start,
            window_end=window_end,
        )


def get_delivery_reminder_service() -> IDeliveryReminderService:
    return DeliveryReminderService()
