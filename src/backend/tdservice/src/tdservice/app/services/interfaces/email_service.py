from abc import ABC, abstractmethod


class IEmailService(ABC):
    @abstractmethod
    def send_reset_password_email(
        self, email: str, code: str, user_name: str | None = None
    ) -> bool: ...

    @abstractmethod
    def send_verification_email(
        self, email: str, code: str, user_name: str | None = None,
        *, expires_in_minutes: int | None = None,
    ) -> bool: ...

    @abstractmethod
    def send_store_member_invitation_email(
        self, email: str, token: str, local_nombre: str, expiration_hours: int
    ) -> bool: ...
