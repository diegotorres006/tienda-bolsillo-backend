from abc import ABC, abstractmethod

from tdservice.app.schemas.request.forgot_password import ForgotPasswordRequest
from tdservice.app.schemas.response.forgot_password import ForgotPasswordResponse


class IPasswordResetService(ABC):
    @abstractmethod
    def request_password_reset(
        self, request_email: ForgotPasswordRequest
    ) -> ForgotPasswordResponse: ...
