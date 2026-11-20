from datetime import UTC, datetime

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
from tdservice.app.models.Usuario import Usuario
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

    def _active_resets(self):
        return self.db.query(PasswordReset).filter(
            PasswordReset.estado == EstadoPasswordResetEnum.ACTIVO,
            PasswordReset.used_at.is_(None),
        )

    def _locked_user(self, condition) -> Usuario | None:
        return self.db.query(Usuario).filter(condition).with_for_update().populate_existing().first()

    @staticmethod
    def _check_attempts(record: PasswordReset) -> None:
        if record.intentos_fallidos >= _MAX_RESET_ATTEMPTS:
            raise InvalidResetTokenError(
                "Demasiados intentos fallidos. Solicita un nuevo codigo de verificacion"
            )

    def _check_usable(self, record: PasswordReset) -> None:
        if record.is_used() or record.estado != EstadoPasswordResetEnum.ACTIVO:
            raise ResetTokenAlreadyUsedError("El codigo ya fue utilizado")
        if record.is_expired():
            raise ExpiredResetTokenError("El codigo ha expirado")
        self._check_attempts(record)

    def _find_scoped_reset(self, email: str, code: str) -> tuple[PasswordReset, Usuario]:
        normalized = email.strip().lower()
        user = self._locked_user(Usuario.email == normalized)
        if user is None:
            raise InvalidResetTokenError("Codigo de verificacion invalido")
        record = (self._active_resets().filter(PasswordReset.usuario_id == user.id)
                  .order_by(PasswordReset.created_at.desc(), PasswordReset.id.desc())
                  .with_for_update().populate_existing().first())
        if record is None or record.email.strip().lower() != normalized:
            raise InvalidResetTokenError("Codigo de verificacion invalido")
        self._check_usable(record)
        if not verify_password(code, record.code_hash):
            record.intentos_fallidos += 1
            self.db.commit()
            raise InvalidResetTokenError("Codigo de verificacion invalido")
        return record, user

    def _find_legacy_reset(self, code: str) -> tuple[PasswordReset, Usuario]:
        # Compatibilidad con los clientes móviles que aún no envían correo.
        candidates = self._active_resets().order_by(PasswordReset.created_at.desc()).all()
        if candidates:
            self._check_attempts(candidates[0])
        matches = [(r.id, r.usuario_id, r.code_hash) for r in candidates if verify_password(code, r.code_hash)]

        if not matches:
            if candidates:
                latest = (self._active_resets().filter(PasswordReset.id == candidates[0].id)
                          .with_for_update().populate_existing().first())
                if latest is not None:
                    self._check_attempts(latest)
                    latest.intentos_fallidos += 1
                    self.db.commit()
            raise InvalidResetTokenError("Codigo de verificacion invalido")

        if len(matches) > 1:
            raise InvalidResetTokenError("Codigo ambiguo. Solicita un nuevo codigo de verificacion")

        reset_id, user_id, verified_hash = matches[0]
        user = self._locked_user(Usuario.id == user_id)
        if user is None:
            raise EmailNotFoundError("No existe el usuario asociado al token de reseteo")
        record = (self.db.query(PasswordReset).filter(PasswordReset.id == reset_id)
                  .with_for_update().populate_existing().first())
        if (record is None or record.usuario_id != user.id or record.code_hash != verified_hash
                or record.email.strip().lower() != user.email.strip().lower()):
            raise InvalidResetTokenError("Codigo de verificacion invalido")
        self._check_usable(record)
        return record, user

    def verify_reset_code(self, email: str, code: str) -> VerifyResetCodeResponse:
        """Valida un código de reset sin cambiar aún la contraseña."""
        self._find_scoped_reset(email, code)

        return VerifyResetCodeResponse(
            message="Codigo de verificacion valido",
            valid=True,
        )

    def reset_password(self, request: ResetPasswordRequest) -> ResetPasswordResponse:
        """
        Cambia la contrasena usando token valido
        """
        try:
            record, user = (self._find_scoped_reset(request.email, request.code) if request.email is not None
                            else self._find_legacy_reset(request.code))
            user.password_hash = get_password_hash(request.new_password)
            user.updated_at = datetime.now()
            record.used_at = datetime.now(UTC)
            record.estado = EstadoPasswordResetEnum.INACTIVO
            self.db.flush()
            self._active_resets().filter(PasswordReset.usuario_id == user.id).update(
                {PasswordReset.estado: EstadoPasswordResetEnum.INACTIVO}, synchronize_session=False,
            )
            self.db.commit()
        except Exception:
            self.db.rollback()
            raise

        return ResetPasswordResponse(
            message="La contrasena ha sido actualizada exitosamente", success=True
        )


def get_password_update_service(db: Session = Depends(get_db)) -> IPasswordUpdateService:
    return PasswordUpdateService(db)
