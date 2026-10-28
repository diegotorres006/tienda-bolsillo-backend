from abc import ABC, abstractmethod

from sqlalchemy.orm import Session

from tdservice.app.schemas.request.login_request import LoginRequest
from tdservice.app.schemas.response.login_response import LoginResponse


class ILoginService(ABC):
    @abstractmethod
    def login(self, db: Session, data: LoginRequest) -> LoginResponse: ...
