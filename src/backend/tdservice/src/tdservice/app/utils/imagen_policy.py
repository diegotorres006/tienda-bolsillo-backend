"""Política única de imágenes: qué formatos entran, cuánto pueden pesar y
contra qué presupuesto las comprime el cliente.

Cada pantalla que sube una foto traía sus propios números -- siete
combinaciones distintas de resolución y calidad, sin nada en común, y la del
comprobante de pago sin redimensionar en absoluto, así que una foto de 12 MP
entraba tal cual. El peso de lo que llegaba a la base dependía de por dónde
había entrado, y ningún endpoint comprobaba nada: `foto_base64` exigía
`min_length=100` y punto.

Los presets no aplanan los números, porque un avatar y una cédula no tienen
por qué pesar lo mismo: unifican el método y ponen un techo que el servidor
sí verifica. El cliente comprime apuntando a `objetivo_kb`; el servidor
rechaza por encima de `maximo_kb`. La franja entre ambos absorbe que la
compresión del teléfono no acierte al byte exacto.

Estos valores viven en código y no en `parametros_sistema` a propósito:
tienen que moverse en el mismo despliegue que su espejo del cliente
(`lib/utils/image_policy.dart`). Bajar el techo por DB sin actualizar la app
no ahorraría espacio, solo haría que la app subiera fotos que el servidor
rechaza. Lo que sí es parámetro de sistema es cuántas imágenes admite un
pedido o una oferta, que el cliente consulta en vez de suponer.

El piso de calidad real -- que la foto tenga dimensiones suficientes para
que se distinga algo -- se comprueba en el cliente, donde la imagen ya está
decodificada y el usuario puede elegir otra. Acá abajo solo hay un piso de
bytes contra payloads truncados: un mínimo de peso más ambicioso rechazaría
fotos legítimas, porque una pared lisa o un papel en blanco comprimen a muy
poco sin dejar de ser la foto que el cliente quiso mandar.
"""

import base64
import binascii
from dataclasses import dataclass

# Un JPEG válido con cabecera y datos no baja de acá; por debajo lo que
# llegó está truncado o vacío.
MINIMO_KB = 1

# Lo verifica el cliente, pero el número se define acá para que backend y app
# no lo declaren cada uno por su lado.
MINIMO_LADO_PX = 200


@dataclass(frozen=True)
class PresetImagen:
    """Presupuesto de una imagen según para qué se usa.

    Las dimensiones son las que aplica el cliente al seleccionar; acá se
    declaran para que backend y app no las definan cada uno por su lado. Lo
    que este módulo comprueba es el formato y el peso.
    """

    nombre: str
    lado_mayor_px: int
    objetivo_kb: int
    maximo_kb: int
    alto_max_px: int | None = None


AVATAR = PresetImagen("avatar", lado_mayor_px=600, objetivo_kb=80, maximo_kb=150)
CATALOGO = PresetImagen("catalogo", lado_mayor_px=1600, objetivo_kb=300, maximo_kb=400)
COMPROBANTE = PresetImagen(
    "comprobante", lado_mayor_px=2048, objetivo_kb=400, maximo_kb=550
)
DOCUMENTO = PresetImagen("documento", lado_mayor_px=2048, objetivo_kb=500, maximo_kb=800)
# El único slot apaisado, de ahí el alto acotado aparte.
BANNER = PresetImagen(
    "banner", lado_mayor_px=1600, objetivo_kb=300, maximo_kb=400, alto_max_px=900
)

MIMES_PERMITIDOS = frozenset(
    {
        "image/jpeg",
        "image/png",
        "image/gif",
        "image/bmp",
        "image/tiff",
        "image/heic",
    }
)

_FIRMAS: tuple[tuple[bytes, str], ...] = (
    (b"\xff\xd8\xff", "image/jpeg"),
    (b"\x89PNG\r\n\x1a\n", "image/png"),
    (b"GIF87a", "image/gif"),
    (b"GIF89a", "image/gif"),
    (b"BM", "image/bmp"),
    (b"II*\x00", "image/tiff"),
    (b"MM\x00*", "image/tiff"),
)

_MARCAS_HEIC = frozenset({b"heic", b"heix", b"hevc", b"hevx", b"mif1", b"msf1"})

MENSAJE_FORMATO_INVALIDO = (
    "El archivo no es una imagen válida. Usa una foto en JPG o PNG."
)


def detectar_mime_imagen(contenido: bytes) -> str | None:
    """MIME real de la imagen según sus magic bytes, o None si no reconoce
    el formato.

    Devuelve `image/webp` aunque WebP no esté permitido: quien llama decide
    si lo rechaza con un mensaje propio o con el genérico.
    """
    for firma, mime in _FIRMAS:
        if contenido.startswith(firma):
            return mime

    if len(contenido) >= 12:
        if contenido[:4] == b"RIFF" and contenido[8:12] == b"WEBP":
            return "image/webp"
        if contenido[4:8] == b"ftyp" and contenido[8:12] in _MARCAS_HEIC:
            return "image/heic"

    return None


def validar_imagen_bytes(contenido: bytes, preset: PresetImagen) -> str:
    """Valida una imagen ya decodificada contra el presupuesto del preset.

    Returns:
        El MIME detectado por magic bytes.

    Raises:
        ValueError: Si el formato no está permitido o el peso queda fuera de
            rango.
    """
    mime = detectar_mime_imagen(contenido)
    if mime is None or mime not in MIMES_PERMITIDOS:
        raise ValueError(MENSAJE_FORMATO_INVALIDO)

    peso_kb = len(contenido) / 1024
    if peso_kb > preset.maximo_kb:
        raise ValueError(
            f"La imagen pesa {peso_kb:.0f} KB y el máximo es {preset.maximo_kb} KB. "
            "Elige otra foto."
        )
    if peso_kb < MINIMO_KB:
        raise ValueError(
            "La imagen llegó incompleta. Vuelve a intentarlo."
        )

    return mime


def normalizar_base64(valor: str) -> str:
    """Quita el prefijo `data:image/...;base64,` si viene incluido.

    Parte del código de la app manda la imagen con prefijo y parte sin él,
    así que lo que llega no es homogéneo.
    """
    if valor.startswith("data:"):
        _, _, resto = valor.partition(",")
        return resto
    return valor


def validar_imagen_base64(valor: str, preset: PresetImagen) -> str:
    """Valida una imagen que llega en base64 y la devuelve normalizada.

    Returns:
        El base64 sin prefijo `data:`, listo para guardar.

    Raises:
        ValueError: Si no decodifica, no es una imagen de formato aceptado o
            su peso queda fuera del rango del preset.
    """
    limpio = normalizar_base64(valor)

    try:
        contenido = base64.b64decode(limpio, validate=True)
    except (binascii.Error, ValueError):
        raise ValueError(MENSAJE_FORMATO_INVALIDO)

    validar_imagen_bytes(contenido, preset)
    return limpio


def validar_imagen_base64_opcional(
    valor: str | None, preset: PresetImagen
) -> str | None:
    """Igual que `validar_imagen_base64` pero deja pasar el campo ausente."""
    if not valor:
        return valor
    return validar_imagen_base64(valor, preset)


def desde_base64(valor: str) -> tuple[bytes, str]:
    """Convierte a lo que se guarda: los bytes de la imagen y su MIME.

    Las imágenes viajan en base64 dentro del JSON de subida pero se
    almacenan en binario, así que esta es la frontera donde dejan de ser
    texto. Los schemas ya validaron formato y peso; acá el decode no puede
    fallar salvo que alguien construya el modelo salteándose el schema, y en
    ese caso conviene que reviente ruidosamente.
    """
    contenido = base64.b64decode(normalizar_base64(valor), validate=True)
    mime = detectar_mime_imagen(contenido)
    if mime is None:
        raise ValueError(MENSAJE_FORMATO_INVALIDO)
    return contenido, mime


def campos_imagen(valor: str) -> dict[str, object]:
    """kwargs listos para construir cualquiera de los modelos de imagen.

    Las cinco tablas guardan lo mismo con los mismos dos nombres de columna,
    así que quien las crea no tiene por qué repetir el par en cada sitio.
    """
    contenido, mime = desde_base64(valor)
    return {"contenido": contenido, "mime_type": mime}


def construir_imagenes(modelo, fotos_base64: list[str], **fk):
    """Instancia las imágenes de un pedido o una oferta, ya numeradas.

    `orden` es la posición en la lista que mandó el cliente, y la portada es
    la de orden más bajo. Vive acá y no en cada repositorio para que pedido y
    oferta no puedan discrepar sobre qué foto es la primera.
    """
    from datetime import datetime

    return [
        modelo(**campos_imagen(foto), orden=i, created_at=datetime.now(), **fk)
        for i, foto in enumerate(fotos_base64)
    ]


def validar_cantidad(fotos: list[str], maximo: int, sujeto: str) -> None:
    """Comprueba el tope de fotos.

    El tope es parámetro de sistema, así que se lee con una sesión y no puede
    vivir en el schema: esta comprobación es del servicio.
    """
    if len(fotos) > maximo:
        raise ValueError(
            f"Puedes adjuntar hasta {maximo} fotos {sujeto} y enviaste {len(fotos)}."
        )
