from abc import ABC, abstractmethod

from tdservice.app.schemas.request.reset_password import ResetPasswordRequest
from tdservice.app.schemas.response.reset_password import ResetPasswordResponse
from tdservice.app.schemas.response.verify_reset_code import VerifyResetCodeResponse


class IPasswordUpdateService(ABC):
    @abstractmethod
    def verify_reset_code(self, email: str, code: str) -> VerifyResetCodeResponse: ...

    @abstractmethod
    def reset_password(self, request: ResetPasswordRequest) -> ResetPasswordResponse: ...
