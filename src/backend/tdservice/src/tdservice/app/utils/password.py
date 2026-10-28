"""
Módulo de Utilidades Criptográficas.

Este archivo abstrae la lógica de hashing y verificación de contraseñas.
Utiliza 'pwdlib' como envoltorio moderno y 'Argon2' como algoritmo subyacente,
garantizando los más altos estándares de seguridad actuales.
"""


from pwdlib import PasswordHash
from pwdlib.hashers.argon2 import Argon2Hasher

password_hash = PasswordHash([Argon2Hasher()])


def hash_password(password: str) -> str:
    """
    Transforma una contraseña en texto plano a un hash seguro para almacenamiento.

    Args:
        password (str): La contraseña en texto plano (ej: "MiClave123").

    Returns:
        str: El hash codificado listo para guardar en la base de datos (DB).
    """
    return password_hash.hash(password)


def verify_password(password: str, password_hash_str: str) -> bool:
    """
    Verifica si una contraseña en texto plano coincide con un hash almacenado.

    Args:
        password (str): La contraseña que el usuario ingresó en el login.
        password_hash_str (str): El hash recuperado de la base de datos.

    Returns:
        bool: True si coinciden, False si no.
    """
    return password_hash.verify(password, password_hash_str)

