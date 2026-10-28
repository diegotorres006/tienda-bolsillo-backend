"""
Cifrado simétrico (AES-256-GCM) + hash de búsqueda (HMAC-SHA256) para
columnas sensibles que necesitan poder mostrarse en texto plano al dueño
del dato (ej. el número de cuenta bancaria de un proveedor) -- a
diferencia de contraseñas/códigos (ver utils/password.py), acá el valor
original SÍ hace falta poder recuperarlo, no solo verificarlo.

AES-GCM en vez de un cifrado determinístico simple: la misma cuenta
produce un resultado distinto cada vez (nonce aleatorio), así que si dos
filas comparten `numero_cuenta` no se nota mirando la columna cifrada. Para
poder seguir buscando duplicados y mantener el UNIQUE de la base sin
descifrar todo, se guarda además un HMAC-SHA256 con una clave separada --
ese sí es determinístico (mismo valor -> mismo hash), pero HMAC no es
reversible: no expone el dato, solo permite comparar igualdad.
"""

import base64
import hashlib
import hmac
import os

from cryptography.hazmat.primitives.ciphers.aead import AESGCM

from tdservice.app.core.config import get_env

_NONCE_SIZE = 12


def _load_key(env_var: str) -> bytes:
    raw = get_env(env_var)
    if not raw:
        raise RuntimeError(
            f"{env_var} no esta configurado (variable de entorno requerida)"
        )
    try:
        key = base64.b64decode(raw, validate=True)
    except Exception as exc:
        raise RuntimeError(f"{env_var} no es base64 válido") from exc
    if len(key) != 32:
        raise RuntimeError(
            f"{env_var} debe decodificar a 32 bytes (AES-256), tiene {len(key)}"
        )
    return key


def encrypt_value(plaintext: str) -> str:
    """Cifra un valor sensible. Devuelve nonce+ciphertext en base64 (un solo string, listo para una columna)."""
    key = _load_key("ACCOUNTS_ENCRYPTION_KEY")
    nonce = os.urandom(_NONCE_SIZE)
    ciphertext = AESGCM(key).encrypt(nonce, plaintext.encode("utf-8"), None)
    return base64.b64encode(nonce + ciphertext).decode("ascii")


def decrypt_value(stored: str) -> str:
    """Inverso de encrypt_value."""
    key = _load_key("ACCOUNTS_ENCRYPTION_KEY")
    raw = base64.b64decode(stored)
    nonce, ciphertext = raw[:_NONCE_SIZE], raw[_NONCE_SIZE:]
    return AESGCM(key).decrypt(nonce, ciphertext, None).decode("utf-8")


def hash_for_lookup(value: str) -> str:
    """HMAC-SHA256 determinístico -- para UNIQUE/búsquedas por igualdad sin poder revertir al valor original."""
    key = _load_key("ACCOUNTS_HMAC_KEY")
    return hmac.new(key, value.encode("utf-8"), hashlib.sha256).hexdigest()
