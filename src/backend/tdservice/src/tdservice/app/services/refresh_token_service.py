from sqlalchemy.orm import Session

from tdservice.app.core.security import (
    ACCESS_TOKEN_EXPIRE_MINUTES,
    create_access_token,
    decode_refresh_token,
    get_refresh_token_expiry,
)
from tdservice.app.models.Usuario import Usuario
from tdservice.app.repository.refresh_token_repository import (
    extend_refresh_token_expiry,
    get_valid_refresh_token,
)
from tdservice.app.schemas.response.login_response import LoginResponse
from tdservice.app.services.interfaces.refresh_token_service import IRefreshTokenService


class InvalidRefreshToken(ValueError):
    pass


class RefreshTokenService(IRefreshTokenService):
    """
    Renueva el access token usando sliding window:
    el refresh token existente se extiende en lugar de rotarse.
    Esto elimina la ventana de inconsistencia entre el commit del backend
    y el save de SharedPreferences en Flutter.
    """

    def refresh(self, db: Session, refresh_token: str) -> LoginResponse:
        try:
            payload = decode_refresh_token(refresh_token)
            subject = payload["sub"]
            if not isinstance(subject, str) or not subject.isascii() or not subject.isdecimal():
                raise ValueError
            user_id = int(subject)
        except (ValueError, KeyError) as exc:
            raise InvalidRefreshToken("Refresh token inválido o malformado") from exc

        record = get_valid_refresh_token(db, refresh_token)
        if record is None or record.usuario_id != user_id:
            raise InvalidRefreshToken("Refresh token inválido, expirado o revocado")

        user = db.query(Usuario).filter(Usuario.id == user_id).first()
        if user is None:
            raise InvalidRefreshToken("Refresh token inválido, expirado o revocado")

        new_access_token = create_access_token({
            "sub": str(user.id),
            "email": user.email,
            "roles": [role.rol for role in user.roles],
        })

        # Sliding window: extender el mismo refresh token, no crear uno nuevo.
        new_expires_at = get_refresh_token_expiry()
        extend_refresh_token_expiry(db, refresh_token, new_expires_at)
        db.commit()

        return LoginResponse(
            access_token=new_access_token,
            refresh_token=refresh_token,
            token_type="bearer",
            user_id=user_id,
            access_token_expires_in=ACCESS_TOKEN_EXPIRE_MINUTES * 60,
        )


def get_refresh_token_service() -> IRefreshTokenService:
    return RefreshTokenService()
