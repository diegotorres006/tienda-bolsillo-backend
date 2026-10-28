import asyncio
from abc import ABC, abstractmethod

from fastapi import WebSocket


class ICallConnectionManager(ABC):
    """Gestiona las conexiones WS activas por llamada (singleton de proceso)."""

    @abstractmethod
    async def connect(self, call_id: str, user_id: int, ws: WebSocket) -> bool: ...

    @abstractmethod
    async def disconnect(self, call_id: str, user_id: int) -> None: ...

    @abstractmethod
    def register_grace_task(self, call_id: str, user_id: int, task: asyncio.Task) -> None: ...

    @abstractmethod
    def is_connected(self, call_id: str, user_id: int) -> bool: ...

    @abstractmethod
    def connected_count(self, call_id: str) -> int: ...

    @abstractmethod
    async def send(self, call_id: str, user_id: int, payload: dict) -> None: ...

    @abstractmethod
    async def broadcast(self, call_id: str, payload: dict) -> None: ...

    @abstractmethod
    async def close_call(self, call_id: str, reason: str) -> None: ...
