"""Política de tamaño para PDFs adjuntos como evidencia de oferta.

Hermano de `imagen_policy.py`, pero para PDFs: un PDF no siempre se puede
recomprimir sin perder legibilidad, así que acá no hay objetivo de
compresión, solo un techo de rechazo. Reutiliza `DB_CONFIG.max_document_size_bytes`
-- el mismo límite que ya gobierna los documentos de identidad en
`files.py::validate_document_file` -- en vez de declarar un número aparte
que pudiera desalinearse.
"""

import base64
import binascii

from tdservice.app.core.config import DB_CONFIG

FIRMA_PDF = b"%PDF"

MENSAJE_FORMATO_INVALIDO = "El archivo no es un PDF válido."


def validar_pdf_bytes(contenido: bytes) -> None:
    """Valida un PDF ya decodificado contra la firma de archivo y el
    presupuesto de bytes.

    Raises:
        ValueError: Si no es un PDF real o supera el tamaño máximo.
    """
    if not contenido.startswith(FIRMA_PDF):
        raise ValueError(MENSAJE_FORMATO_INVALIDO)

    maximo = DB_CONFIG.max_document_size_bytes
    if len(contenido) > maximo:
        maximo_mb = maximo / (1024 * 1024)
        peso_mb = len(contenido) / (1024 * 1024)
        raise ValueError(
            f"El PDF pesa {peso_mb:.1f} MB y el máximo es {maximo_mb:.0f} MB. "
            "Exporta el PDF en menor resolución o sube uno más liviano."
        )


def normalizar_base64(valor: str) -> str:
    """Quita el prefijo `data:application/pdf;base64,` si viene incluido."""
    if valor.startswith("data:"):
        _, _, resto = valor.partition(",")
        return resto
    return valor


def validar_pdf_base64(valor: str) -> str:
    """Valida un PDF que llega en base64 y lo devuelve normalizado.

    Returns:
        El base64 sin prefijo `data:`, listo para guardar.

    Raises:
        ValueError: Si no decodifica o no pasa `validar_pdf_bytes`.
    """
    limpio = normalizar_base64(valor)

    try:
        contenido = base64.b64decode(limpio, validate=True)
    except (binascii.Error, ValueError):
        raise ValueError(MENSAJE_FORMATO_INVALIDO)

    validar_pdf_bytes(contenido)
    return limpio


def validar_pdf_base64_opcional(valor: str | None) -> str | None:
    """Igual que `validar_pdf_base64` pero deja pasar el campo ausente."""
    if not valor:
        return valor
    return validar_pdf_base64(valor)


def pdf_desde_base64(valor: str) -> bytes:
    """Convierte el base64 ya validado por el schema a los bytes que se
    guardan. El schema ya comprobó formato y peso; acá el decode no puede
    fallar salvo que alguien construya el modelo salteándose el schema."""
    contenido = base64.b64decode(normalizar_base64(valor), validate=True)
    if not contenido.startswith(FIRMA_PDF):
        raise ValueError(MENSAJE_FORMATO_INVALIDO)
    return contenido
