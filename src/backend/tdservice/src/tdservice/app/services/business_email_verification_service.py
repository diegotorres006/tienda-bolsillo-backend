import hashlib
import hmac
import logging
import secrets
import threading
from datetime import datetime, timedelta

from fastapi import HTTPException, status
from pydantic import ValidationError
from sqlalchemy import func, select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session, sessionmaker
from tdservice.app.utils.email_validation import normalize_and_validate_email_deliverability

from tdservice.app.core.config import get_env_int
from tdservice.app.core.exceptions import DataUsageNotAcceptedError, TermsNotAcceptedError
from tdservice.app.core.rate_limit import check_rate_limit
from tdservice.app.core.security import SECRET_KEY
from tdservice.app.models import BusinessEmailVerification, BusinessEmailVerificationHistory, Usuario
from tdservice.app.models.enums import TipoDocumentoEnum
from tdservice.app.schemas.request.business_email import (
    BusinessEmailRequestPayload,
    BusinessEmailVerifyRequest,
)
from tdservice.app.schemas.request.proveedor import ProveedorSignupRequest
from tdservice.app.schemas.response.business_email import (
    BusinessEmailRequestResponse,
    BusinessEmailVerifyResponse,
)
from tdservice.app.schemas.response.usuario import UsuarioProveedorSignupResponse
from tdservice.app.services.email_service import DurableEmailError, EmailService
from tdservice.app.services.signup_service import SignupService
from tdservice.app.utils.password import hash_password, verify_password

logger = logging.getLogger(__name__)

MAX_VERIFICATION_ATTEMPTS = 5
RESEND_COOLDOWN_SECONDS = get_env_int(
    "BUSINESS_EMAIL_RESEND_COOLDOWN_SECONDS", 60, positive_only=True
)
CODE_EXPIRE_MINUTES = get_env_int(
    "BUSINESS_EMAIL_CODE_EXPIRE_MINUTES", 30, positive_only=True
)
PROOF_EXPIRE_SECONDS = get_env_int(
    "BUSINESS_EMAIL_PROOF_EXPIRE_SECONDS", 1800, positive_only=True
)
REQUEST_RATE_LIMIT_MAX_IP = get_env_int(
    "BUSINESS_EMAIL_RATE_LIMIT_MAX_IP", 20, positive_only=True
)
REQUEST_RATE_LIMIT_WINDOW_IP = get_env_int(
    "BUSINESS_EMAIL_RATE_LIMIT_WINDOW_IP", 60, positive_only=True
)
VERIFY_RATE_LIMIT_MAX_IP = get_env_int(
    "BUSINESS_EMAIL_VERIFY_RATE_LIMIT_MAX_IP", 30, positive_only=True
)
VERIFY_RATE_LIMIT_WINDOW_IP = get_env_int(
    "BUSINESS_EMAIL_VERIFY_RATE_LIMIT_WINDOW_IP", 60, positive_only=True
)


def _sha256(value: str) -> str:
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def _code_hmac(email: str, code: str) -> str:
    # Derivamos una subclave dedicada para evitar reutilizar el secreto JWT directo sobre los códigos OTP.
    subkey = hmac.new(
        SECRET_KEY.encode("utf-8"),
        b"business-email-verification-v1",
        hashlib.sha256,
    ).digest()
    return hmac.new(
        subkey,
        f"{email}:{code}".encode("utf-8"),
        hashlib.sha256,
    ).hexdigest()


def _extract_primary_phone(signup_data: ProveedorSignupRequest) -> str | None:
    if not signup_data.locales:
        return None
    phones = signup_data.locales[0].telefonos or []
    for phone in phones:
        tipo = getattr(phone, "tipo_telefono", None)
        if tipo == "PRINCIPAL" or str(tipo).endswith("PRINCIPAL"):
            return phone.numero.strip()
    return phones[0].numero.strip() if phones else None


class BusinessEmailVerificationService:
    """Gestiona la validación temprana de correo previa al wizard Mi Negocio (Opción 1)."""

    def __init__(
        self,
        email_service: EmailService | None = None,
        signup_service: SignupService | None = None,
    ) -> None:
        self._email_service = email_service
        self._signup_service = signup_service

    def _get_email_service(self) -> EmailService:
        return self._email_service if self._email_service is not None else EmailService()

    def _get_signup_service(self) -> SignupService:
        return self._signup_service if self._signup_service is not None else SignupService()

    def request_verification(
        self,
        db: Session,
        payload: BusinessEmailRequestPayload,
        client_ip: str,
    ) -> BusinessEmailRequestResponse:
        if not payload.usuario.acepta_terminos:
            raise TermsNotAcceptedError("Debes aceptar los términos y condiciones.")
        if not payload.usuario.acepta_uso_datos:
            raise DataUsageNotAcceptedError("Debes aceptar la política de uso de datos.")

        normalized_email = normalize_and_validate_email_deliverability(
            str(payload.usuario.email)
        )
        normalized_phone = payload.telefono.strip()

        check_rate_limit(
            f"business-email-req:ip:{client_ip}",
            max_requests=REQUEST_RATE_LIMIT_MAX_IP,
            window_segundos=REQUEST_RATE_LIMIT_WINDOW_IP,
            mensaje="Demasiadas solicitudes de verificación. Intenta nuevamente en un minuto.",
        )

        existing_user = (
            db.query(Usuario.id)
            .filter(func.lower(Usuario.email) == normalized_email)
            .first()
        )
        if existing_user is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="El correo electrónico ya está registrado.",
            )

        record = (
            db.query(BusinessEmailVerification)
            .filter(BusinessEmailVerification.email == normalized_email)
            .with_for_update()
            .first()
        )
        now = datetime.now()

        if record is not None:
            if payload.challenge is not None and not hmac.compare_digest(
                record.challenge_hash, _sha256(payload.challenge)
            ):
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="La sesión de verificación no coincide o expiró. Vuelve a enviar el código desde el paso 1.",
                )
            elapsed = (now - record.last_sent_at).total_seconds()
            if elapsed < RESEND_COOLDOWN_SECONDS:
                wait_seconds = max(1, int(RESEND_COOLDOWN_SECONDS - elapsed))
                raise HTTPException(
                    status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                    detail=f"Espera {wait_seconds} segundos antes de solicitar otro código.",
                )

        code = secrets.token_hex(3)
        challenge = secrets.token_urlsafe(32)
        challenge_hash = _sha256(challenge)
        password_hashed = hash_password(payload.usuario.password)

        code_expires_at = now + timedelta(minutes=CODE_EXPIRE_MINUTES)
        if record is None:
            record = BusinessEmailVerification(
                email=normalized_email,
                challenge_hash=challenge_hash,
                code_hmac=_code_hmac(normalized_email, code),
                code_expires_at=code_expires_at,
                password_hash=password_hashed,
                telefono=normalized_phone,
                acepta_terminos=True,
                acepta_uso_datos=True,
                intentos_fallidos=0,
                last_sent_at=now,
                verified_at=None,
                proof_hash=None,
                proof_expires_at=None,
                delivery_status="pending",
                delivery_error=None,
            )
            db.add(record)
        else:
            db.execute(update(BusinessEmailVerificationHistory).where(
                BusinessEmailVerificationHistory.challenge_hash == record.challenge_hash,
                BusinessEmailVerificationHistory.status == "pending",
            ).values(status="failed", finished_at=now))
            record.challenge_hash = challenge_hash
            record.code_hmac = _code_hmac(normalized_email, code)
            record.code_expires_at = code_expires_at
            record.password_hash = password_hashed
            record.telefono = normalized_phone
            record.acepta_terminos = True
            record.acepta_uso_datos = True
            record.intentos_fallidos = 0
            record.last_sent_at = now
            record.verified_at = None
            record.proof_hash = None
            record.proof_expires_at = None
            record.delivery_status = "pending"
            record.delivery_error = None

        db.add(BusinessEmailVerificationHistory(
            challenge_hash=challenge_hash, email=normalized_email, issued_at=now,
        ))
        try:
            db.commit()
        except IntegrityError as exc:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail="Ya hay una solicitud de verificación en curso para este correo. Espera un momento.",
            ) from exc

        # Envío en segundo plano (mismo patrón no bloqueante que EmailPreVerificationService)
        # para responder de inmediato y que el usuario pueda abrir la ventana del código al instante.
        bind = db.get_bind()
        self._dispatch_email_background(normalized_email, code, challenge_hash, bind)

        return BusinessEmailRequestResponse(
            email=normalized_email,
            challenge=challenge,
            expires_in_minutes=CODE_EXPIRE_MINUTES,
        )

    @staticmethod
    def _locked_delivery_record(db: Session, email: str) -> BusinessEmailVerification | None:
        return db.scalar(select(BusinessEmailVerification).where(
            BusinessEmailVerification.email == email,
        ).with_for_update())

    def _claim_delivery(self, bind, email: str, challenge_hash: str) -> bool:
        history = BusinessEmailVerificationHistory
        SessionCls = sessionmaker(bind=bind)
        with SessionCls() as db, db.begin():
            current = self._locked_delivery_record(db, email)
            now = datetime.now()
            pending = update(history).where(history.challenge_hash == challenge_hash, history.status == "pending")
            if (current is None or current.challenge_hash != challenge_hash
                    or current.verified_at is not None or current.code_expires_at <= now):
                db.execute(pending.values(status="failed", finished_at=now))
                return False
            claimed = db.scalar(pending.values(status="uncertain", attempted_at=now).returning(history.challenge_hash))
            return claimed is not None

    def _record_delivery_outcome(self, bind, email: str, challenge_hash: str, outcome: str) -> None:
        history = BusinessEmailVerificationHistory
        SessionCls = sessionmaker(bind=bind)
        with SessionCls() as db, db.begin():
            current = self._locked_delivery_record(db, email)
            finished = db.scalar(update(history).where(
                history.challenge_hash == challenge_hash, history.status == "uncertain",
                history.attempted_at.is_not(None), history.finished_at.is_(None),
            ).values(status=outcome, finished_at=datetime.now()).returning(history.challenge_hash))
            if finished is None or current is None or current.challenge_hash != challenge_hash:
                return
            current.delivery_status = "sent" if outcome == "sent" else "failed"
            current.delivery_error = (None if outcome == "sent" else
                "No se pudo confirmar la entrega del código. Si no llega, usa reenviar código.")

    def _dispatch_email_background(self, email: str, code: str, challenge_hash: str, bind) -> threading.Thread:

        def _send() -> None:
            try:
                if not self._claim_delivery(bind, email, challenge_hash):
                    return
            except Exception:
                logger.warning("No se pudo reclamar la entrega de la verificación")
                return

            try:
                sent = self._get_email_service().send_verification_email(
                    email=email,
                    code=code,
                    user_name=None,
                    expires_in_minutes=CODE_EXPIRE_MINUTES,
                )
                outcome = "sent" if sent else "failed"
            except DurableEmailError as exc:
                outcome = "failed" if exc.outcome in ("failed", "safe_retry") else "uncertain"
            except Exception:
                outcome = "uncertain"
            if outcome != "sent":
                logger.warning("El envío de verificación no se confirmó")
            try:
                self._record_delivery_outcome(bind, email, challenge_hash, outcome)
            except Exception:
                logger.warning("No se pudo registrar el resultado de entrega de la verificación")

        thread = threading.Thread(target=_send, daemon=True)
        thread.start()
        return thread

    def get_delivery_status(self, db: Session, email: str, challenge: str) -> dict:
        normalized_email = email.strip().lower()
        record = (
            db.query(BusinessEmailVerification)
            .filter(BusinessEmailVerification.email == normalized_email)
            .first()
        )
        if record is None or not hmac.compare_digest(
            record.challenge_hash, _sha256(challenge.strip())
        ):
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Solicitud de verificación no encontrada.",
            )
        return {
            "delivery_status": getattr(record, "delivery_status", "pending") or "pending",
            "delivery_error": getattr(record, "delivery_error", None),
        }

    def verify_code(
        self,
        db: Session,
        payload: BusinessEmailVerifyRequest,
        client_ip: str,
    ) -> BusinessEmailVerifyResponse:
        normalized_email = str(payload.email).strip().lower()
        normalized_code = payload.code.strip().lower()

        check_rate_limit(
            f"business-email-verify:ip:{client_ip}",
            max_requests=VERIFY_RATE_LIMIT_MAX_IP,
            window_segundos=VERIFY_RATE_LIMIT_WINDOW_IP,
            mensaje="Demasiados intentos de verificación. Intenta nuevamente en un minuto.",
        )

        record = (
            db.query(BusinessEmailVerification)
            .filter(BusinessEmailVerification.email == normalized_email)
            .with_for_update()
            .first()
        )
        if record is None or not hmac.compare_digest(
            record.challenge_hash, _sha256(payload.challenge)
        ):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="La verificación no es válida o expiró. Solicita un nuevo código.",
            )

        if record.intentos_fallidos >= MAX_VERIFICATION_ATTEMPTS:
            raise HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail="Demasiados intentos fallidos. Solicita un nuevo código de verificación.",
            )

        now = datetime.now()
        if now >= record.code_expires_at:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="El código de verificación expiró. Solicita uno nuevo.",
            )

        expected_hmac = _code_hmac(normalized_email, normalized_code)
        if not hmac.compare_digest(record.code_hmac, expected_hmac):
            record.intentos_fallidos += 1
            attempts = record.intentos_fallidos
            db.commit()
            if attempts >= MAX_VERIFICATION_ATTEMPTS:
                raise HTTPException(
                    status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                    detail="Demasiados intentos fallidos. Solicita un nuevo código de verificación.",
                )
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Código de verificación incorrecto.",
            )

        existing_user = (
            db.query(Usuario.id)
            .filter(func.lower(Usuario.email) == normalized_email)
            .first()
        )
        if existing_user is not None:
            db.delete(record)
            db.commit()
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="El correo electrónico ya está registrado.",
            )

        proof = secrets.token_urlsafe(32)
        record.proof_hash = _sha256(proof)
        record.verified_at = now
        record.proof_expires_at = now + timedelta(seconds=PROOF_EXPIRE_SECONDS)
        record.intentos_fallidos = 0
        db.commit()

        return BusinessEmailVerifyResponse(
            verification_proof=proof,
            expires_in=PROOF_EXPIRE_SECONDS,
        )

    def complete_registration(
        self,
        db: Session,
        email: str,
        verification_proof: str,
        signup_payload: str,
        documentos: dict[TipoDocumentoEnum, list],
    ) -> UsuarioProveedorSignupResponse:
        normalized_email = email.strip().lower()
        proof = verification_proof.strip()
        if not normalized_email or len(proof) < 40:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="La verificación de correo no es válida.",
            )

        try:
            signup_data = ProveedorSignupRequest.model_validate_json(signup_payload)
        except ValidationError as exc:
            errors = [
                {
                    "type": err.get("type", "validation_error"),
                    "loc": list(err.get("loc", ())),
                    "msg": str(err.get("msg", "Dato inválido")),
                }
                for err in exc.errors()
            ]
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                detail=errors,
            ) from exc

        record = (
            db.query(BusinessEmailVerification)
            .filter(BusinessEmailVerification.email == normalized_email)
            .with_for_update()
            .first()
        )
        if (
            record is None
            or record.proof_hash is None
            or record.proof_expires_at is None
            or not hmac.compare_digest(record.proof_hash, _sha256(proof))
        ):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="La verificación de correo no es válida o ya fue utilizada.",
            )

        if datetime.now() >= record.proof_expires_at:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="La verificación de correo expiró. Vuelve al paso 1 para validar tu correo nuevamente.",
            )

        if str(signup_data.usuario.email).strip().lower() != normalized_email:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="El correo del registro no coincide con el correo verificado.",
            )

        if not verify_password(signup_data.usuario.password, record.password_hash):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="La contraseña cambió después de validar el correo. Vuelve al paso 1 para validarlo nuevamente.",
            )

        if (
            not signup_data.usuario.acepta_terminos
            or not signup_data.usuario.acepta_uso_datos
            or signup_data.usuario.acepta_terminos != record.acepta_terminos
            or signup_data.usuario.acepta_uso_datos != record.acepta_uso_datos
        ):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="La aceptación de términos y uso de datos no coincide con la verificación inicial.",
            )

        primary_phone = _extract_primary_phone(signup_data)
        if primary_phone != record.telefono:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="El teléfono de contacto cambió después de validar el correo. Vuelve al paso 1 para validarlo nuevamente.",
            )

        # Eliminamos el registro antes de delegar para que el commit atómico de SignupService
        # consuma la prueba en una sola transacción; si el alta falla, el rollback la preserva.
        db.delete(record)
        db.flush()
        try:
            response = self._get_signup_service().register_provider(
                db, signup_data, documentos
            )
            db.commit()
            return response
        except Exception:
            db.rollback()
            raise
