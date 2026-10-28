from fastapi import Depends
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.exceptions import (
    EmailNotFoundError,
    ExpiredResetTokenError,
    InvalidResetTokenError,
    ResetTokenAlreadyUsedError,
)
from tdservice.app.core.security import get_password_hash, verify_password
from tdservice.app.models.enums import EstadoPasswordResetEnum
from tdservice.app.models.PasswordReset import PasswordReset
from tdservice.app.repository.user_repository import (
    get_user_by_email,
    invalidate_all_reset_tokens,
    mark_reset_token_as_used,
    update_user_password,
)
from tdservice.app.schemas.request.reset_password import ResetPasswordRequest
from tdservice.app.schemas.response.reset_password import ResetPasswordResponse
from tdservice.app.schemas.response.verify_reset_code import VerifyResetCodeResponse
from tdservice.app.services.interfaces.password_update_service import (
    IPasswordUpdateService,
)

_MAX_RESET_ATTEMPTS = 5


class PasswordUpdateService(IPasswordUpdateService):
    """
    Actualizar la contrasena de un usuario usando un token de reseteo valido.
    - validar el token de reseteo.
    - actualizar la contrasena del usuario.
    - marcar el token como usado.
    """

    def __init__(self, db: Session):
        self.db = db

    def _find_matching_reset(self, code: str, email: str | None = None) -> tuple[PasswordReset, str]:
        """Busca un reset activo que coincida con el código (y opcionalmente email)."""
        query = self.db.query(PasswordReset).filter(
            PasswordReset.estado == EstadoPasswordResetEnum.ACTIVO,
            PasswordReset.used_at.is_(None),
        )
        if email:
            query = query.filter(PasswordReset.email == email.strip().lower())

        candidates: list[PasswordReset] = query.order_by(PasswordReset.created_at.desc()).all()

        # El código es de solo 6 dígitos y vive hasta RESET_TOKEN_EXPIRE_MINUTES
        # sin ningún rate limiting en el endpoint, así que sin este límite de
        # intentos era adivinable por fuerza bruta (~1M combinaciones). Se
        # bloquea sobre el reset más reciente, que es el que de hecho se
        # intenta verificar.
        if candidates and candidates[0].intentos_fallidos >= _MAX_RESET_ATTEMPTS:
            raise InvalidResetTokenError(
                "Demasiados intentos fallidos. Solicita un nuevo codigo de verificacion"
            )

        # El filtro por email ya corrió en la query de arriba cuando se pasó
        # uno -- acá solo queda comparar el código contra el hash Argon2 de
        # cada candidato (ya no hace falta decodificar nada, pr.email es la
        # fuente de verdad).
        matches: list[tuple[PasswordReset, str]] = [
            (pr, pr.email) for pr in candidates if verify_password(code, pr.code_hash)
        ]

        if not matches:
            if candidates:
                candidates[0].intentos_fallidos += 1
                self.db.commit()
            raise InvalidResetTokenError("Codigo de verificacion invalido")

        if len(matches) > 1:
            raise InvalidResetTokenError("Codigo ambiguo. Solicita un nuevo codigo de verificacion")

        return matches[0]

    def verify_reset_code(self, email: str, code: str) -> VerifyResetCodeResponse:
        """Valida un código de reset sin cambiar aún la contraseña."""
        match, _ = self._find_matching_reset(code=code, email=email)

        if match.is_expired():
            raise ExpiredResetTokenError("El codigo ha expirado")

        if match.is_used():
            raise ResetTokenAlreadyUsedError("El codigo ya fue utilizado")

        return VerifyResetCodeResponse(
            message="Codigo de verificacion valido",
            valid=True,
        )

    def reset_password(self, request: ResetPasswordRequest) -> ResetPasswordResponse:
        """
        Cambia la contrasena usando token valido
        """
        match, email = self._find_matching_reset(
            code=request.code,
            email=request.email,
        )

        if match.is_expired():
            raise ExpiredResetTokenError("El codigo ha expirado")

        if match.is_used():
            raise ResetTokenAlreadyUsedError("El codigo ya fue utilizado")

        user = get_user_by_email(self.db, email)
        if not user:
            raise EmailNotFoundError(
                "No existe el usuario asociado al token de reseteo"
            )

        new_password_hash = get_password_hash(request.new_password)
        update_user_password(
            db=self.db, usuario_id=user.id, new_password_hash=new_password_hash
        )

        mark_reset_token_as_used(self.db, match.id)
        invalidate_all_reset_tokens(self.db, user.id)

        return ResetPasswordResponse(
            message="La contrasena ha sido actualizada exitosamente", success=True
        )


def get_password_update_service(db: Session = Depends(get_db)) -> IPasswordUpdateService:
    return PasswordUpdateService(db)
