"""Security helpers for JWT auth, password hashing, and token expiration."""

import os
import uuid
from datetime import UTC, datetime, timedelta
from importlib.metadata import PackageNotFoundError
from importlib.metadata import version as package_version

from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from jose import JWTError, jwt
from sqlalchemy.orm import Session, joinedload

from tdservice.app.core.config import get_env_int
from tdservice.app.core.database import get_db
from tdservice.app.core.permissions import AccionCLAD, has_permission
from tdservice.app.models import Usuario
from tdservice.app.models.enums import EstadoUsuarioEnum
from tdservice.app.utils.password import hash_password
from tdservice.app.utils.password import verify_password as verify_password_argon2


def _get_env_int(name: str, default: int) -> int:
    return get_env_int(name, default, positive_only=True)


def _resolve_secret_key() -> str:
    secret = os.getenv("JWT_SECRET_KEY")
    if secret:
        return secret

    environment = os.getenv("ENVIRONMENT") or os.getenv("ENV")
    if environment is not None and environment.lower() in {"dev", "development", "local", "test"}:
        return "insecure-dev-secret-change-me"

    raise RuntimeError(
        "JWT_SECRET_KEY environment variable is required. "
        "Set ENVIRONMENT=development explicitly to use the insecure dev default."
    )


SECRET_KEY = _resolve_secret_key()
ALGORITHM = "HS256"
ACCESS_TOKEN_EXPIRE_MINUTES = _get_env_int("ACCESS_TOKEN_EXPIRE_MINUTES", 1440)  # 1 día; para testing corto usar env var, ej: ACCESS_TOKEN_EXPIRE_MINUTES=2
RESET_TOKEN_EXPIRE_MINUTES = _get_env_int("RESET_TOKEN_EXPIRE_MINUTES", 60)
# Refresh token — producción: 7 * 24 * 60 (10080 min = 7 días)
REFRESH_TOKEN_EXPIRE_MINUTES = _get_env_int("REFRESH_TOKEN_EXPIRE_MINUTES", 10080)  # 7 días; para testing corto usar env var, ej: REFRESH_TOKEN_EXPIRE_MINUTES=5


def _resolve_backend_version() -> str:
    """
    Intenta obtener la versión del backend desde la variable de entorno BACKEND_TOKEN_VERSION.
    Si no está definida, intenta obtenerla del paquete tdservice.

    Returns:
        str: Versión del backend para incluir en los tokens JWT. Si no se puede resolver, devuelve "1.0.0".
    """
 
    env_version = os.getenv("BACKEND_TOKEN_VERSION")
    if env_version:
        return env_version

    try:
        return package_version("tdservice")
    except PackageNotFoundError:
        return "1.0.0"


BACKEND_TOKEN_VERSION = _resolve_backend_version()

# Versión del protocolo WebSocket soportada por el backend
WEBSOCKET_PROTOCOL_VERSION = os.getenv("WEBSOCKET_PROTOCOL_VERSION", "1.0.0")


security_scheme = HTTPBearer()

def verify_password(plain: str, hashed: str) -> bool:
    """
    Verifica si la contraseña en texto plano coincide con una contraseña previamente hasheada.

    Args:
        plain (str): Contraseña en texto plano
        hashed (str): Contraseña hasheada con Argon2

    Returns:
        bool: True si las contraseñas coinciden, False en caso contrario
    """
    return verify_password_argon2(plain, hashed)


def get_password_hash(password: str) -> str:
    """
    Genera un hash Argon2 de una contraseña en texto plano.

    Args:
        password (str): Contraseña en texto plano

    Returns:
        str: Hash Argon2 de la contraseña
    """
    return hash_password(password)


def create_access_token(
    data: dict, expires_minutes: int = ACCESS_TOKEN_EXPIRE_MINUTES
) -> str:
    """
    Genera un token JWT firmado y con fecha de expiración.

    Args:
        data (dict): Datos que se incluirán en el payload del token,
                     normalmente el id del usuario o email.
        expires_minutes (int): Tiempo de expiración en minutos.

    Returns:
        str: Token JWT en formato string.
    """
    to_encode = data.copy()
    expire = datetime.now(UTC) + timedelta(minutes=expires_minutes)
    # JWT payload must be JSON-serializable; use UNIX timestamp for dates
    to_encode["exp"] = int(expire.timestamp())
    to_encode.setdefault("backend_version", BACKEND_TOKEN_VERSION)
    to_encode.setdefault("websocket_protocol_version", WEBSOCKET_PROTOCOL_VERSION)
    # Distingue este token de un refresh/reset token que use el mismo
    # SECRET_KEY/algoritmo — ver el check de "type" en decode_access_token().
    to_encode.setdefault("type", "access")

    return jwt.encode(to_encode, SECRET_KEY, algorithm=ALGORITHM)


def decode_access_token(token: str) -> dict:
    """
    Decodifica y valida un token JWT

    Args:
        token (str): Token JWT enviado por el cliente

    Returns:
        dict: Payload del token si es válido

    Raises:
        jwt.ExpiredSignatureError: Si el token expiró
        jwt.InvalidTokenError: Si el token es inválido o ha sido modificado
        jose.JWTError: Si el token es de otro tipo (refresh/reset_password) —
            firmado con el mismo SECRET_KEY/algoritmo, así que sin este
            chequeo un refresh token (vigente muchos días más que un access
            token) se podía usar como credencial completa en cualquier
            endpoint autenticado, incluyendo los WebSocket de chat.py y
            streaming.py que llaman a esta función directamente.
    """
    payload = jwt.decode(token, SECRET_KEY, algorithms=[ALGORITHM])
    token_type = payload.get("type")
    # Los tokens emitidos antes de este fix no llevan "type" — se siguen
    # aceptando como access token para no invalidar sesiones activas.
    if token_type is not None and token_type != "access":
        raise JWTError("Token inválido: no es un access token")
    return payload

def create_refresh_token(user_id: int) -> str:
    """
    Genera un JWT de refresh token. Solo contiene el user_id y type=refresh.
    Se valida adicionalmente contra la BD (tabla refresh_tokens).

    Para testing usar: REFRESH_TOKEN_EXPIRE_MINUTES=5
    Para producción (7 días): REFRESH_TOKEN_EXPIRE_MINUTES=10080

    "jti" (id unico) evita que dos logins del mismo usuario dentro del mismo
    segundo generen el JWT byte-a-byte identico -- exp solo tiene precision
    de segundo, y sin jti el segundo INSERT chocaba contra el UNIQUE de
    refresh_tokens.token_hash (ej. doble tap en "iniciar sesion", reintento
    de red, o el login "pago_web" inmediatamente despues del login normal).
    """
    expire = datetime.now(UTC) + timedelta(minutes=REFRESH_TOKEN_EXPIRE_MINUTES)
    payload = {
        "sub": str(user_id),
        "type": "refresh",
        "exp": int(expire.timestamp()),
        "jti": uuid.uuid4().hex,
    }
    return jwt.encode(payload, SECRET_KEY, algorithm=ALGORITHM)


def decode_refresh_token(token: str) -> dict:
    """
    Decodifica y valida un refresh token JWT.
    La expiración se verifica exclusivamente contra expires_at en BD
    (via get_valid_refresh_token), no contra el claim exp del JWT.
    Esto permite sliding window sin re-emitir el token.

    Raises:
        ValueError: si el token es inválido o no es de tipo refresh.
    """
    try:
        payload = jwt.decode(
            token,
            SECRET_KEY,
            algorithms=[ALGORITHM],
            options={"verify_exp": False},
        )
        if payload.get("type") != "refresh":
            raise ValueError("Token inválido: no es un refresh token")
        user_id = payload.get("sub")
        if user_id is None:
            raise ValueError("Token inválido: falta sub")
        return payload
    except JWTError:
        raise ValueError("Refresh token inválido o malformado")


def get_refresh_token_expiry() -> datetime:
    return datetime.now(UTC) + timedelta(minutes=REFRESH_TOKEN_EXPIRE_MINUTES)


def get_token_expiration() -> datetime:
    """
    Calcula y devuelve la fecha y hora de expiracion de un token JWT

    Returns:
        datetime: fecha y hora de expiracion del token
    """
    return datetime.now(UTC) + timedelta(minutes=RESET_TOKEN_EXPIRE_MINUTES)

def get_current_user(
    credentials: HTTPAuthorizationCredentials = Depends(security_scheme),
    db: Session = Depends(get_db),
) -> Usuario:
    """
    Obtiene el usuario actual autenticado mediante JWT token.
    """
    token = credentials.credentials

    try:
        # decode_access_token() ya rechaza tokens que no sean de tipo
        # "access" (ver docstring ahí) — mismo chequeo para REST, ambos
        # WebSocket (chat.py, streaming.py) y /auth/decode-token, que
        # también decodifican con esta función.
        payload = decode_access_token(token)
        user_id = payload.get("sub")
        if user_id is None:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Token inválido: no contiene ID de usuario",
                headers={"WWW-Authenticate": "Bearer"},
            )
        user_id_int = int(user_id)
    except JWTError:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Token inválido o expirado",
            headers={"WWW-Authenticate": "Bearer"},
        )
    except (TypeError, ValueError):
        # "sub" no es un id numérico (ej. un reset_password token, cuyo
        # "sub" es el email) — mismo caso que un token inválido.
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Token inválido: ID de usuario malformado",
            headers={"WWW-Authenticate": "Bearer"},
        )

    # joinedload evita una segunda query a `usuario_roles` cuando el
    # request accede a current_user.roles (require_permission, get_active_roles).
    user = (
        db.query(Usuario)
        .options(joinedload(Usuario.roles))
        .filter(Usuario.id == user_id_int)
        .first()
    )
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Usuario no encontrado",
        )
    if user.estado == EstadoUsuarioEnum.INACTIVO:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Cuenta deshabilitada",
            headers={"WWW-Authenticate": "Bearer"},
        )
    # Una cuenta suspendida solo se reactiva por la puerta del login, nunca
    # arrastrando un token viejo: la suspension revoca los refresh tokens, pero
    # un access token ya emitido sigue siendo criptograficamente valido hasta
    # que expira.
    if user.estado == EstadoUsuarioEnum.SUSPENDIDO_VOLUNTARIO:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Cuenta suspendida. Inicia sesión para reactivarla.",
            headers={"WWW-Authenticate": "Bearer"},
        )
    return user

def require_permission(recurso: str, accion: AccionCLAD):
    """
    Dependency factory de FastAPI: exige que el usuario autenticado tenga
    al menos un rol activo con permiso `accion` sobre `recurso`, segun la
    matriz CLAD centralizada en `tdservice.app.core.permissions.ROLE_PERMISSIONS`.
    """

    def _checker(current_user: Usuario = Depends(get_current_user)) -> Usuario:
        roles_activos = {r.rol for r in current_user.roles if r.activo}
        if not any(has_permission(rol, recurso, accion) for rol in roles_activos):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail=f"No tienes permiso para '{accion.value}' sobre '{recurso}'.",
            )
        return current_user

    return _checker


def get_client(db: Session, current_user: Usuario):
    from tdservice.app.models.Cliente import Cliente

    cliente = db.query(Cliente).filter(Cliente.usuario_id == current_user.id).first()
    if not cliente:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Cliente no encontrado para este usuario",
        )
    return cliente


def require_cliente_nivel1_aprobado(db: Session, current_user: Usuario):
    """
    Igual que `get_client`, pero además exige que el cliente ya tenga su
    identidad verificada (Nivel 1 aprobado). Usar en los endpoints donde el
    cliente pide, paga o recibe -- un cliente en Nivel 0 (o Nivel 1 todavía
    pendiente/rechazado) puede navegar y editar su perfil, pero no ejecutar
    esas acciones.
    """
    from tdservice.app.core.exceptions import ClienteNivelInsuficienteError
    from tdservice.app.models.enums import NivelRegistroClienteEnum

    cliente = get_client(db, current_user)
    if cliente.nivel_registro != NivelRegistroClienteEnum.N1_APROBADO:
        raise ClienteNivelInsuficienteError(
            "Debes completar la verificación de tu identidad antes de pedir, pagar o recibir."
        )
    return cliente


def get_provider(db: Session, current_user: Usuario):
    # proveedor_operado resuelve tanto al dueño como a una cuenta delegada de
    # sucursal (Fase 2 / HU-2a) -- este es el chokepoint que usa la mayoría
    # de los endpoints de proveedor (categorías, pagos, transacciones,
    # métricas, streaming, requests), así que arreglarlo acá les da acceso
    # a miembros delegados sin tocar cada uno por separado.
    proveedor = current_user.proveedor_operado
    if not proveedor:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Proveedor no encontrado para este usuario",
        )
    return proveedor


def require_proveedor_nivel1_aprobado(db: Session, current_user: Usuario):
    """
    Igual que `get_provider`, pero además exige que el negocio ya tenga su
    identidad verificada (Nivel 1 aprobado, estado ACTIVO) y al menos una
    cuenta bancaria activa. Usar en los endpoints donde el proveedor
    oferta, cobra o entrega -- un proveedor en PERFIL_INCOMPLETO (Nivel 0)
    o PENDIENTE (Nivel 1 en revisión) puede navegar, ver pedidos por
    radio/categoría y editar su perfil, pero no ejecutar esas acciones.
    """
    from tdservice.app.core.exceptions import ProveedorNivelInsuficienteError
    from tdservice.app.models.enums import EstadoProveedorEnum
    from tdservice.app.repository import cuenta_repository

    proveedor = get_provider(db, current_user)
    if proveedor.estado != EstadoProveedorEnum.ACTIVO:
        raise ProveedorNivelInsuficienteError(
            "Debes completar la verificación de tu negocio antes de ofertar, cobrar o entregar."
        )
    if not cuenta_repository.get_by_proveedor_id(db, proveedor.id):
        raise ProveedorNivelInsuficienteError(
            "Debes registrar al menos una cuenta bancaria antes de ofertar, cobrar o entregar."
        )
    return proveedor