from abc import ABC, abstractmethod

from sqlalchemy.orm import Session

from tdservice.app.schemas.request.verify_email import VerifyEmailRequest
from tdservice.app.schemas.response.verify_email import VerifyEmailResponse


class IEmailVerificationService(ABC):
    @abstractmethod
    def verify_email(self, db: Session, request: VerifyEmailRequest) -> VerifyEmailResponse: ...

    @abstractmethod
    def resend_verification_code(self, db: Session, email: str) -> VerifyEmailResponse: ...
