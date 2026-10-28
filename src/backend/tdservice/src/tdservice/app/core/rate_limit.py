"""
Rate limiter simple en memoria (ventana fija) por clave arbitraria --
mismo patrón que ya usaba chat_service.py para mensajes, generalizado acá
para reusarlo también en endpoints públicos sin sesión.

No sirve si el backend corre en más de una réplica/proceso a la vez: cada
uno lleva su propio conteo en memoria, no hay estado compartido. Alcanza
mientras el backend corra como un solo contenedor (ver compose.yaml).
"""

import time

from fastapi import HTTPException, status

_buckets: dict[str, tuple[float, int]] = {}


def check_rate_limit(
    key: str, *, max_requests: int, window_segundos: int, mensaje: str
) -> None:
    """Lanza HTTPException 429 si `key` superó max_requests en la ventana."""
    now = time.monotonic()
    bucket = _buckets.get(key)

    if bucket is None or (now - bucket[0]) >= window_segundos:
        _buckets[key] = (now, 1)
        return

    window_start, count = bucket
    if count >= max_requests:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS, detail=mensaje
        )

    _buckets[key] = (window_start, count + 1)
