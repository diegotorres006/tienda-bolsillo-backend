from abc import ABC, abstractmethod

from sqlalchemy.orm import Session

from tdservice.app.schemas.request.verify_email import VerifyEmailRequest
from tdservice.app.schemas.response.usuario import (
    UsuarioClienteSignupResponse,
    UsuarioProveedorSignupResponse,
)
from tdservice.app.schemas.response.verify_email import VerifyEmailResponse


class IEmailPreVerificationService(ABC):
    @abstractmethod
    def request_verification(
        self, db: Session, user_data: dict, resend: bool = False
    ) -> VerifyEmailResponse: ...

    @abstractmethod
    def verify_and_complete_registration(
        self,
        db: Session,
        email: str,
        code: str,
        signup_payload: dict,
        is_provider: bool,
        documento_ruc: list | None = None,
        documento_cedula_representante: list | None = None,
        documento_cert_bancario: list | None = None,
        documento_identificacion: list | None = None,
        documento_nombramiento: list | None = None,
        documento_fotos_establecimiento: list | None = None,
    ) -> UsuarioProveedorSignupResponse | UsuarioClienteSignupResponse: ...

    @abstractmethod
    def verify_and_register(self, db: Session, request: VerifyEmailRequest) -> VerifyEmailResponse: ...

    @abstractmethod
    def resend_verification(self, db: Session, email: str) -> VerifyEmailResponse: ...
