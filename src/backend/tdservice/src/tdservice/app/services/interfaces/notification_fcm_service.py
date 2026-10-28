from abc import ABC, abstractmethod

from fastapi import BackgroundTasks
from sqlalchemy.orm import Session

from tdservice.app.models.enums import EstadoEntregaEnum


class INotificationService(ABC):
    @abstractmethod
    def new_offer_to_client_notify(
        self,
        background_tasks: BackgroundTasks,
        oferta_id: int,
        proveedor_id: int,
        solicitud_id: int,
        items_count: int,
        total: str,
    ) -> None: ...

    @abstractmethod
    def offer_updated_to_client_notify(
        self,
        background_tasks: BackgroundTasks,
        oferta_id: int,
        proveedor_id: int,
        solicitud_id: int,
        total: str,
    ) -> None: ...

    @abstractmethod
    def request_updated_to_providers_notify(
        self, background_tasks: BackgroundTasks, solicitud_id: int, titulo: str
    ) -> None: ...

    @abstractmethod
    def new_request_to_matching_providers_notify(
        self,
        background_tasks: BackgroundTasks,
        solicitud_id: int,
        titulo: str,
        categoria_ids: set[int],
    ) -> None: ...

    @abstractmethod
    def offer_accepted_to_provider_notify(
        self,
        background_tasks: BackgroundTasks,
        oferta_id: int,
        proveedor_id: int,
        solicitud_id: int,
        total: str,
    ) -> None: ...

    @abstractmethod
    def transaction_validated_to_client_notify(
        self,
        background_tasks: BackgroundTasks,
        cliente_id: int,
        transaccion_id: int,
        orden_id: int | None,
    ) -> None: ...

    @abstractmethod
    def order_confirmed_to_client_notify(
        self,
        background_tasks: BackgroundTasks,
        cliente_id: int,
        transaccion_id: int,
        orden_id: int | None,
    ) -> None: ...

    @abstractmethod
    def payment_submitted_to_client_notify(
        self,
        background_tasks: BackgroundTasks,
        cliente_id: int,
        transaccion_id: int,
        orden_id: int | None,
    ) -> None: ...

    @abstractmethod
    def delivery_confirmed_to_provider_notify(
        self,
        background_tasks: BackgroundTasks,
        proveedor_id: int,
        transaccion_id: int,
        orden_id: int | None,
        cliente_id: int | None = None,
    ) -> None: ...

    @abstractmethod
    def delivery_status_updated_to_client_notify(
        self,
        background_tasks: BackgroundTasks,
        cliente_id: int,
        transaccion_id: int,
        orden_id: int | None,
        nuevo_estado: EstadoEntregaEnum,
    ) -> None: ...

    @abstractmethod
    def identity_solicitud_approved_to_client_notify(
        self,
        background_tasks: BackgroundTasks,
        cliente_id: int,
        solicitud_id: int,
    ) -> None: ...

    @abstractmethod
    def identity_solicitud_rejected_to_client_notify(
        self,
        background_tasks: BackgroundTasks,
        cliente_id: int,
        solicitud_id: int,
        motivo: str,
    ) -> None: ...

    @abstractmethod
    def identity_solicitud_approved_to_provider_notify(
        self,
        background_tasks: BackgroundTasks,
        proveedor_id: int,
        solicitud_id: int,
        es_cuenta: bool,
    ) -> None: ...

    @abstractmethod
    def identity_solicitud_rejected_to_provider_notify(
        self,
        background_tasks: BackgroundTasks,
        proveedor_id: int,
        solicitud_id: int,
        motivo: str,
        es_cuenta: bool,
    ) -> None: ...

    @abstractmethod
    def offer_retracted_location_changed_notify(
        self,
        background_tasks: BackgroundTasks,
        oferta_id: int,
    ) -> None: ...

    @abstractmethod
    def internal_note_added_notify(
        self,
        background_tasks: BackgroundTasks,
        solicitud_id: int,
        destinatario_usuario_ids: list[int],
        autor_nombre: str,
        mensaje: str,
    ) -> None: ...

    @abstractmethod
    def transfer_proposed_notify(
        self,
        solicitud_id: int,
        traspaso_id: int,
        destinatario_usuario_ids: list[int],
        origen_local_nombre: str,
    ) -> None: ...

    @abstractmethod
    def transfer_resolved_notify(
        self,
        solicitud_id: int,
        traspaso_id: int,
        destinatario_usuario_ids: list[int],
        resultado_titulo: str,
    ) -> None: ...

    @abstractmethod
    def transfer_unattended_notify(
        self,
        solicitud_id: int,
        destinatario_usuario_ids: list[int],
    ) -> None: ...

    @abstractmethod
    def delivery_confirmation_reminder_to_client(
        self,
        db: Session,
        usuario_id: int,
        transaccion_id: int,
        titulo: str,
        estado_entrega: str,
    ) -> dict: ...

    @abstractmethod
    def delivery_preparation_reminder_to_provider(
        self,
        db: Session,
        usuario_id: int,
        transaccion_id: int,
        titulo: str,
        estado_entrega: str,
    ) -> dict: ...

    @abstractmethod
    def new_payment_voucher_to_provider_notify(
        self,
        background_tasks: BackgroundTasks,
        proveedor_id: int,
        transaccion_id: int,
        total: str,
    ) -> None: ...

    @abstractmethod
    def new_local_payment_to_provider_notify(
        self,
        background_tasks: BackgroundTasks,
        proveedor_id: int,
        transaccion_id: int,
        total: str,
    ) -> None: ...

    @abstractmethod
    def low_rating_to_provider_notify(
        self,
        background_tasks: BackgroundTasks,
        proveedor_usuario_id: int,
        transaccion_id: int,
        puntuacion: int,
        comentario: str | None,
    ) -> None: ...

    @abstractmethod
    def send_to_user(self, db: Session, usuario_id: int, message: dict) -> None:
        """Envía `message` (title/body/data) por FCM a los dispositivos
        activos de un usuario. Primitiva genérica usada por
        PushNotificationEventHandler -- los métodos `*_notify` de arriba
        siguen siendo la vía para eventos de negocio específicos."""
        ...

    @abstractmethod
    def send_to_users(
        self, db: Session, usuario_ids: list[int], message: dict
    ) -> None:
        """Igual que `send_to_user` pero en batch para varios usuarios."""
        ...

    @abstractmethod
    def send_data_only_to_users(self, usuario_id: int, data: dict) -> None:
        """Push data-only (sin title/body) a los dispositivos activos de
        un usuario. Usado por el chat, que arma su propio banner."""
        ...

    @abstractmethod
    def send_call_signal_to_devices(
        self, devices: list, title: str, body: str, data: dict
    ) -> None:
        """Señalización de llamadas: envía a una lista de dispositivos ya
        resueltos por el caller (sin filtrar por cuenta activa -- una
        llamada debe sonar en cualquier cuenta guardada en el
        dispositivo)."""
        ...

    @abstractmethod
    def send_test_ping(self, db: Session, usuario_id: int) -> list[dict]:
        """Ping-Pong de prueba (solo desarrollo)."""
        ...
