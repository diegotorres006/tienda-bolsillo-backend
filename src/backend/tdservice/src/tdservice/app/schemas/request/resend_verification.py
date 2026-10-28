from pydantic import BaseModel, EmailStr, Field


class ResendVerificationRequest(BaseModel):
    email: EmailStr = Field(..., description="Email del usuario para reenviar código")
