from pydantic import BaseModel, EmailStr, Field


class VerifyEmailRequest(BaseModel):
    email: EmailStr = Field(..., description="Email del usuario a verificar")
    code: str = Field(..., min_length=6, max_length=6, description="Código de verificación de 6 dígitos")