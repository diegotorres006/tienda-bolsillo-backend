from abc import ABC, abstractmethod

from sqlalchemy.orm import Session

from tdservice.app.schemas.response.login_response import LoginResponse


class IRefreshTokenService(ABC):
    @abstractmethod
    def refresh(self, db: Session, refresh_token: str) -> LoginResponse: ...
