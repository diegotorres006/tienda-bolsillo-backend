"""Cómo se sirve una imagen por HTTP.

Antes viajaban como base64 dentro de un JSON, lo que costaba un 33% extra de
bytes y dejaba a la imagen sin Content-Type propio: para el cliente y para
cualquier caché intermedia era una cadena de texto más.

El ETag existe porque los ids son estables pero el contenido no: editar un
pedido reemplaza su foto conservando el mismo id, así que un `max-age` a
secas seguiría mostrando la anterior. Con revalidación obligatoria el cliente
pregunta siempre, pero solo baja los bytes cuando de verdad cambiaron.
"""

import hashlib

from fastapi import Request, Response

_CACHE_CONTROL = "private, no-cache, must-revalidate"


def respuesta_imagen(
    contenido: bytes, mime_type: str, request: Request | None = None
) -> Response:
    """Devuelve la imagen en binario, con 304 si el cliente ya la tiene."""
    etag = f'"{hashlib.sha256(contenido).hexdigest()[:32]}"'
    cabeceras = {"ETag": etag, "Cache-Control": _CACHE_CONTROL}

    if request is not None and request.headers.get("if-none-match") == etag:
        return Response(status_code=304, headers=cabeceras)

    return Response(content=contenido, media_type=mime_type, headers=cabeceras)
