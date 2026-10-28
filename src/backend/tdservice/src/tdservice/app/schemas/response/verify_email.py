from pydantic import BaseModel


class VerifyEmailResponse(BaseModel):
    message: str = "Email verificado exitosamente"
    expires_in_minutes: int | None = None