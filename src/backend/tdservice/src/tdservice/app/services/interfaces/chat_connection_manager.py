from abc import ABC, abstractmethod

from fastapi import WebSocket


class IChatConnectionManager(ABC):
    """Gestiona las conexiones WebSocket activas para el chat (singleton de proceso)."""

    @abstractmethod
    async def connect(self, user_id: int, websocket: WebSocket) -> None: ...

    @abstractmethod
    def disconnect(self, user_id: int, websocket: WebSocket) -> None: ...

    @abstractmethod
    def subscribe(self, user_id: int, conversacion_id: int) -> None: ...

    @abstractmethod
    def unsubscribe(self, user_id: int) -> None: ...

    @abstractmethod
    def has_connection(self, user_id: int) -> bool: ...

    @abstractmethod
    def is_watching_chat(self, user_id: int, conversacion_id: int) -> bool: ...

    @abstractmethod
    async def send_to_user(self, user_id: int, payload: dict) -> bool: ...

    @abstractmethod
    async def broadcast_to_chat(
        self, conversacion_id: int, participantes: list[int], payload: dict
    ) -> None: ...
