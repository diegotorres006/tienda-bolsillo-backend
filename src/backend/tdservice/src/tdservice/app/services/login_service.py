import logging
from uuid import UUID as PyUUID

from sqlalchemy.orm import Session

from tdservice.app.core.security import (
    ACCESS_TOKEN_EXPIRE_MINUTES,
    create_access_token,
    create_refresh_token,
    get_refresh_token_expiry,
    verify_password,
)
from tdservice.app.models.enums import EstadoUsuarioEnum
from tdservice.app.repository.refresh_token_repository import (
    enforce_device_cap,
    revoke_all_user_tokens,
    save_refresh_token,
)
from tdservice.app.repository.user_repository import get_user_by_email
from tdservice.app.schemas.request.login_request import LoginRequest
from tdservice.app.schemas.response.login_response import LoginResponse
from tdservice.app.services.account_suspension_service import (
    get_account_suspension_service,
)
from tdservice.app.services.interfaces.login_service import ILoginService

logger = logging.getLogger(__name__)


class LoginService(ILoginService):
    """
    Servicio encargado de manejar el proceso de inicio de sesión.

    Flujo:
    1. Verificar existencia y contraseña del usuario.
    2. Si cuenta_concurrente=False, revocar sesiones anteriores -- salvo que
       el login sea origen="pago_web" (ver LoginRequest.origen): ese login
       nunca revoca, para no cerrarle la sesión del celular a un proveedor
       que solo entró a tiendabolsillo.com a comprar/renovar su plan.
    3. Emitir access token (corta duración) + refresh token (7 días).
    4. Persistir el refresh token en BD para poder revocarlo.
    5. Si cuenta_concurrente=True, topar dispositivos vivos según
       user.max_dispositivos_concurrentes (evict FIFO del más viejo) -- el
       tope es por cuenta, no global, para poder venderlo como upgrade
       (ver refresh_token_repository.enforce_device_cap).
    """

    @staticmethod
    def _parse_device_id(raw: str | None) -> PyUUID | None:
        if raw is None:
            return None
        try:
            return PyUUID(raw)
        except ValueError:
            logger.warning("device_id inválido recibido en login: %r", raw)
            return None

    def login(self, db: Session, data: LoginRequest) -> LoginResponse:
        user = get_user_by_email(db, data.email)
        if not user:
            raise ValueError("Usuario no encontrado")

        if not verify_password(data.password, user.password_hash):
            raise ValueError("Contraseña incorrecta")

        if user.estado == EstadoUsuarioEnum.INACTIVO:
            raise ValueError("Cuenta deshabilitada")

        # Retomar una cuenta suspendida es simplemente volver a entrar: las
        # credenciales ya se validaron arriba, así que no hay nada más que
        # comprobar. Se reactiva acá y no en get_current_user porque ese corre
        # en cada request y no debe tener efectos de escritura.
        cuenta_reactivada = user.estado == EstadoUsuarioEnum.SUSPENDIDO_VOLUNTARIO
        if cuenta_reactivada:
            get_account_suspension_service().reactivate_account(db, user)

        # Sesión única: revocar refresh tokens anteriores si aplica
        if not user.cuenta_concurrente and data.origen != "pago_web":
            revoke_all_user_tokens(db, user.id)

        device_id = self._parse_device_id(data.device_id)

        # cuenta_concurrente=True permite varias sesiones a la vez, pero no
        # ilimitadas: tope por cuenta (evict FIFO del más viejo). No aplica
        # a pago_web (sin device_id) ni al caso sin cuenta_concurrente (ya
        # se revocó todo arriba, no hay nada que topar).
        if user.cuenta_concurrente and data.origen != "pago_web":
            enforce_device_cap(
                db, user.id, device_id, max_devices=user.max_dispositivos_concurrentes
            )

        token_data = {
            "sub": str(user.id),
            "email": user.email,
            "roles": [role.rol for role in user.roles if role.activo],
        }
        access_token = create_access_token(token_data)
        refresh_token = create_refresh_token(user.id)
        expires_at = get_refresh_token_expiry()

        save_refresh_token(db, user.id, refresh_token, expires_at, device_id=device_id)
        db.commit()

        return LoginResponse(
            access_token=access_token,
            refresh_token=refresh_token,
            token_type="bearer",
            user_id=user.id,
            access_token_expires_in=ACCESS_TOKEN_EXPIRE_MINUTES * 60,
            cuenta_reactivada=cuenta_reactivada,
        )


def get_login_service() -> ILoginService:
    return LoginService()
