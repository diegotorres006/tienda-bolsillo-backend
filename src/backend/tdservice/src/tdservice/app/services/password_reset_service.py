import logging
import secrets

from fastapi import Depends
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.exceptions import EmailNotFoundError
from tdservice.app.core.security import get_password_hash, get_token_expiration
from tdservice.app.repository.user_repository import (
    create_password_reset,
    get_user_by_email,
)
from tdservice.app.schemas.request.forgot_password import ForgotPasswordRequest
from tdservice.app.schemas.response.forgot_password import ForgotPasswordResponse
from tdservice.app.services.email_service import EmailService
from tdservice.app.services.interfaces.password_reset_service import (
    IPasswordResetService,
)

logger = logging.getLogger(__name__)

class PasswordResetService(IPasswordResetService):
    """
    Gestiona el proceso de reseteo de contraseñas de usuarios.
    - Validar usuario por email.
    - Generar y almacenar tokens de reseteo.
    - Enviar email con el token al usuario.
    - Invalidar tokens usados o expirados.
    """
    def __init__(self, db: Session):
        self.db = db
        self.email_service = EmailService()

    def request_password_reset(
            self, request_email: ForgotPasswordRequest) -> ForgotPasswordResponse:
        """
        Procesa la solicitud de reseteo de contraseña para un usuario dado su email.
        
        Flow:
        1. Validar que el usuario existe
        2. Invalidar tokens anteriores
        3. Generar nuevo token JWT
        4. Guardar token en base de datos
        5. Enviar email con el token
        
        Args:
            request_email: Objeto con el email del usuario
            
        Returns:
            ResetPasswordResponse: Respuesta con mensaje de confirmación
            
        Raises:
            EmailNotFoundError: Si no existe el usuario
            SMTPEmailError: Si falla el envío del email
        """
        user = get_user_by_email(self.db, request_email.email)
        if not user:
            raise EmailNotFoundError("No existe el usuario con el email proporcionado")

        code = f"{secrets.randbelow(900000) + 100000:06d}"
        expires_at = get_token_expiration()

        logger.info("Generating reset token for email=%s", request_email.email)

        password_reset = create_password_reset(
            db=self.db,
            usuario_id=user.id,
            email=request_email.email,
            code_hash=get_password_hash(code),
            expires_at=expires_at,
        )

        logger.info(
            "Saved new PasswordReset id=%s for usuario_id=%s (email=%s)",
            password_reset.id,
            user.id,
            request_email.email,
        )

        user_name = getattr(user, "nombre", None)

        # Intentar enviar el email. Solo si el envío tiene éxito, invalidamos
        # los tokens anteriores (exceptuando el recién creado). Si falla el envío,
        # eliminamos el token recién creado para evitar dejar tokens huérfanos.
        try:
            logger.info("Sending reset email for PasswordReset id=%s to %s", password_reset.id, request_email.email)
            self.email_service.send_reset_password_email(
                email=request_email.email,
                code=code,
                user_name=user_name,
            )

            logger.info("Email send accepted for PasswordReset id=%s", password_reset.id)

            # Invalida otros tokens ahora que el email fue aceptado por el proveedor
            from tdservice.app.repository.user_repository import (
                invalidate_other_reset_tokens,
            )

            invalidate_other_reset_tokens(self.db, user.id, exclude_id=password_reset.id)

            logger.info("Completed password reset flow for usuario_id=%s", user.id)

            return ForgotPasswordResponse(
                message="Hemos enviado un código de 6 dígitos a tu correo para restablecer tu contraseña"
            )

        except Exception as e:
            logger.error("Failed to send reset email for PasswordReset id=%s: %s", password_reset.id, str(e))
            from tdservice.app.repository.user_repository import (
                delete_password_reset_by_id,
            )

            try:
                delete_password_reset_by_id(self.db, password_reset.id)
                logger.info("Cleanup: deleted PasswordReset id=%s after failed send", password_reset.id)
            except Exception:
                logger.exception("Cleanup failed while deleting PasswordReset id=%s", password_reset.id)

            # Re-lanzar error de envío para que el handler superior convierta a HTTP
            raise


def get_password_reset_service(db: Session = Depends(get_db)) -> IPasswordResetService:
    return PasswordResetService(db)

