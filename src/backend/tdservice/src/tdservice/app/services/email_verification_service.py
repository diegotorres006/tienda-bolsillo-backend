import logging
import secrets
import threading
from datetime import datetime

from fastapi import HTTPException, status
from sqlalchemy.orm import Session

from tdservice.app.models import Usuario
from tdservice.app.schemas.request.verify_email import VerifyEmailRequest
from tdservice.app.schemas.response.verify_email import VerifyEmailResponse
from tdservice.app.services.email_service import EmailService
from tdservice.app.services.interfaces.email_verification_service import (
    IEmailVerificationService,
)
from tdservice.app.utils.verification import (
    get_verification_expiration_delta,
    get_verification_expiration_minutes,
)

logger = logging.getLogger(__name__)

# Mismo límite y misma razón que _MAX_VERIFICATION_ATTEMPTS en
# email_pre_verification_service.py: el código es adivinable por fuerza
# bruta sin este contador (6 chars hex, sin rate limiting en el endpoint).
_MAX_VERIFICATION_ATTEMPTS = 5


class EmailVerificationService(IEmailVerificationService):
    def verify_email(self, db: Session, request: VerifyEmailRequest) -> VerifyEmailResponse:
        """
        Verifica el código de email para un usuario.

        Args:
            db (Session): Sesión de base de datos.
            request (VerifyEmailRequest): Datos de verificación.

        Returns:
            VerifyEmailResponse: Respuesta de verificación exitosa.

        Raises:
            HTTPException: Si el código es inválido o expirado.
        """
        user = db.query(Usuario).filter(Usuario.email == request.email).first()
        if not user:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Usuario no encontrado"
            )

        if user.email_verified:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Email ya verificado"
            )

        if user.intentos_verificacion_email >= _MAX_VERIFICATION_ATTEMPTS:
            raise HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail="Demasiados intentos fallidos. Solicita un nuevo código de verificación."
            )

        if user.email_verification_code != request.code:
            user.intentos_verificacion_email += 1
            db.commit()
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Código de verificación incorrecto"
            )

        if user.code_expires_at < datetime.now():
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Código de verificación expirado"
            )

        user.email_verified = True
        user.email_verification_code = None
        user.code_expires_at = None
        user.intentos_verificacion_email = 0
        user.estado = "ACTIVO"

        db.commit()

        return VerifyEmailResponse()

    def resend_verification_code(self, db: Session, email: str) -> VerifyEmailResponse:
        """
        Reenvía el código de verificación por email.

        Args:
            db (Session): Sesión de base de datos.
            email (str): Email del usuario.

        Returns:
            VerifyEmailResponse: Respuesta de reenvío exitoso.

        Raises:
            HTTPException: Si el usuario no existe o ya está verificado.
        """
        user = db.query(Usuario).filter(Usuario.email == email).first()
        if not user:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Usuario no encontrado"
            )

        if user.email_verified:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Email ya verificado"
            )

        verification_code = secrets.token_hex(3)
        expires_at = datetime.now() + get_verification_expiration_delta()

        user.email_verification_code = verification_code
        user.code_expires_at = expires_at
        user.intentos_verificacion_email = 0

        db.commit()

        email_service = EmailService()
        user_name = user.cliente.primer_nombre if user.cliente else (user.proveedor.razon_social if user.proveedor else None)

        # Envío asincrónico - el código ya quedó válido en BD, no bloquear
        # la respuesta al usuario esperando al proveedor SMTP.
        def _send_email_async():
            try:
                email_service.send_verification_email(email, verification_code, user_name)
                logger.info(f"Email de verificación reenviado a {email} (background)")
            except Exception as e:
                logger.warning(f"Error reenviando email de verificación a {email}: {e!s}")

        threading.Thread(target=_send_email_async, daemon=True).start()

        return VerifyEmailResponse(
            message="Código reenviado exitosamente",
            expires_in_minutes=get_verification_expiration_minutes(),
        )


def get_email_verification_service() -> IEmailVerificationService:
    return EmailVerificationService()