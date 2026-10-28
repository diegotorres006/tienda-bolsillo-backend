"""Validación de la referencia de entrega.

Un pedido ya no lleva provincia/cantón/parroquia y las calles son
opcionales: el punto del mapa más este texto es todo lo que tiene el
repartidor para los últimos 50 metros. Un campo obligatorio de texto libre
se llena con "." o "casa" si nadie lo defiende, y el pedido queda
"completo" mientras la entrega sigue fallando -- que es justo el problema
que la ubicación explícita salió a resolver.
"""

import re

MIN_LONGITUD_REFERENCIA = 10
MAX_LONGITUD_REFERENCIA = 1000

_TIENE_LETRA = re.compile(r"[^\W\d_]", re.UNICODE)

MENSAJE_REFERENCIA_INVALIDA = (
    "Describe el lugar con un poco más de detalle: por ejemplo "
    '"Casa verde, portón negro, junto a la panadería".'
)


def validar_referencia_entrega(valor: str) -> str:
    """Normaliza y valida una referencia de entrega.

    Returns:
        La referencia sin espacios sobrantes.

    Raises:
        ValueError: Si el texto no describe realmente cómo llegar.
    """
    referencia = " ".join((valor or "").split())

    if len(referencia) < MIN_LONGITUD_REFERENCIA:
        raise ValueError(MENSAJE_REFERENCIA_INVALIDA)

    if not _TIENE_LETRA.search(referencia):
        raise ValueError(MENSAJE_REFERENCIA_INVALIDA)

    # "aaaaaaaaaa" y "..........": pasan el largo mínimo sin decir nada.
    if len(set(referencia.replace(" ", ""))) < 4:
        raise ValueError(MENSAJE_REFERENCIA_INVALIDA)

    # Una sola palabra tampoco alcanza para ubicar una puerta.
    palabras = [p for p in referencia.split(" ") if len(p) >= 2]
    if len(palabras) < 2:
        raise ValueError(MENSAJE_REFERENCIA_INVALIDA)

    return referencia
