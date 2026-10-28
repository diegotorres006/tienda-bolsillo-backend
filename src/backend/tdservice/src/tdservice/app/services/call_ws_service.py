"""
CallConnectionManager: infraestructura de WebSockets para llamadas 1 a 1.

Responsabilidad única: gestionar el estado de conexiones WS por llamada.
Sin lógica de negocio — esa vive en LlamadaService.

Ciclo de vida del socket:
  - Se abre al iniciar o al recibir incoming_call (antes de contestar).
  - Se cierra al terminar la llamada (ended / rejected / timeout / network_loss).
  - Máximo 2 conexiones por call_id: una del cliente, una del proveedor.
"""

import asyncio

from fastapi import WebSocket

from tdservice.app.services.interfaces.call_ws_service import ICallConnectionManager

CALL_WS_GRACE_SECONDS: int = 20
CALL_WS_PING_TIMEOUT: int = 10
CALL_WS_MAX_RECONNECTS: int = 5
CALL_WS_TIMER_INTERVAL: int = 5


class CallConnectionManager(ICallConnectionManager):
    """Gestiona las conexiones WS activas por llamada."""

    def __init__(self) -> None:
        self._connections: dict[str, dict[int, WebSocket]] = {}
        # Tareas de grace period pendientes: "call_id:user_id" → Task
        self._grace_tasks: dict[str, asyncio.Task] = {}
        # Contador de reconexiones: "call_id:user_id" → int
        self._reconnect_count: dict[str, int] = {}

    async def connect(self, call_id: str, user_id: int, ws: WebSocket) -> bool:
        """
        Acepta la conexión WS.
        - Retorna False si se supera CALL_WS_MAX_RECONNECTS (anti-flood).
        - Cierra la conexión anterior del mismo usuario si existe.
        - Cancela el grace period en curso (reconexión dentro del plazo).
        """
        key = f"{call_id}:{user_id}"

        if self._reconnect_count.get(key, 0) >= CALL_WS_MAX_RECONNECTS:
            return False
        self._reconnect_count[key] = self._reconnect_count.get(key, 0) + 1

        old = self._connections.get(call_id, {}).get(user_id)
        if old:
            try:
                await old.close(code=1008, reason="Nueva conexión del mismo usuario")
            except Exception:
                pass

        if task := self._grace_tasks.pop(key, None):
            task.cancel()
            # Reconexión legítima dentro del grace period: resetear contador anti-flood
            self._reconnect_count[key] = 1

        await ws.accept()
        self._connections.setdefault(call_id, {})[user_id] = ws
        return True

    async def disconnect(self, call_id: str, user_id: int) -> None:
        self._connections.get(call_id, {}).pop(user_id, None)
        if not self._connections.get(call_id):
            self._connections.pop(call_id, None)

    def register_grace_task(self, call_id: str, user_id: int, task: asyncio.Task) -> None:
        self._grace_tasks[f"{call_id}:{user_id}"] = task

    def is_connected(self, call_id: str, user_id: int) -> bool:
        return user_id in self._connections.get(call_id, {})

    def connected_count(self, call_id: str) -> int:
        return len(self._connections.get(call_id, {}))

    async def send(self, call_id: str, user_id: int, payload: dict) -> None:
        if ws := self._connections.get(call_id, {}).get(user_id):
            try:
                await ws.send_json(payload)
            except Exception:
                pass

    async def broadcast(self, call_id: str, payload: dict) -> None:
        for ws in list(self._connections.get(call_id, {}).values()):
            try:
                await ws.send_json(payload)
            except Exception:
                pass

    async def close_call(self, call_id: str, reason: str) -> None:
        """Cierra todas las conexiones de una llamada y limpia el estado asociado."""
        for ws in list(self._connections.get(call_id, {}).values()):
            try:
                await ws.close(code=1000, reason=reason)
            except Exception:
                pass
        self._connections.pop(call_id, None)
        for key in [k for k in list(self._grace_tasks) if k.startswith(f"{call_id}:")]:
            if t := self._grace_tasks.pop(key, None):
                t.cancel()
        for key in [k for k in list(self._reconnect_count) if k.startswith(f"{call_id}:")]:
            self._reconnect_count.pop(key, None)


call_manager = CallConnectionManager()


def get_call_connection_manager() -> ICallConnectionManager:
    """Dependency provider: siempre devuelve el mismo singleton de proceso
    (las conexiones WS activas viven en memoria, no por-request)."""
    return call_manager
