from abc import ABC, abstractmethod

from sqlalchemy.orm import Session

from tdservice.app.models.Chat import Conversacion, Mensaje


class IChatService(ABC):
    @abstractmethod
    def get_mensaje_imagen(
        self,
        db: Session,
        mensaje_id: int,
        cliente_id: int | None,
        proveedor_id: int | None,
    ) -> tuple[bytes, str]:
        """Bytes de la imagen de un mensaje y su MIME."""

    @abstractmethod
    def get_or_create(
        self, db: Session, oferta_id: int, cliente_id: int, proveedor_id: int
    ) -> tuple[Conversacion, bool]: ...

    @abstractmethod
    def get_conversacion_for_user(
        self,
        db: Session,
        conversacion_id: int,
        cliente_id: int | None = None,
        proveedor_id: int | None = None,
    ) -> tuple[Conversacion, str]: ...

    @abstractmethod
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
    ) -> Mensaje: ...

    @abstractmethod
    def list_for_cliente(
        self, db: Session, cliente_id: int, page: int = 1, limit: int = 20
    ) -> dict: ...

    @abstractmethod
    def list_for_proveedor(
        self, db: Session, proveedor_id: int, page: int = 1, limit: int = 20
    ) -> dict: ...

    @abstractmethod
    def get_mensajes(
        self,
        db: Session,
        conversacion_id: int,
        cliente_id: int | None,
        proveedor_id: int | None,
        page: int = 1,
        limit: int = 50,
    ) -> dict: ...

    @abstractmethod
    def mark_read(
        self,
        db: Session,
        conversacion_id: int,
        cliente_id: int | None,
        proveedor_id: int | None,
    ) -> int: ...

    @abstractmethod
    def bloquear_por_aceptacion(
        self,
        db: Session,
        solicitud_id: int,
        oferta_aceptada_id: int,
        cliente_id: int,
        proveedor_id: int,
    ) -> int: ...

    @abstractmethod
    def bloquear_expirados_post_aceptacion(self, db: Session) -> int: ...

    @abstractmethod
    def bloquear_por_cierre(self, db: Session, solicitud_id: int) -> int: ...

    @abstractmethod
    async def notify_oferta_actualizada(self, oferta_id: int, proveedor_id: int) -> None: ...

    @abstractmethod
    async def notify_solicitud_actualizada(self, solicitud_id: int, cliente_id: int) -> None: ...
