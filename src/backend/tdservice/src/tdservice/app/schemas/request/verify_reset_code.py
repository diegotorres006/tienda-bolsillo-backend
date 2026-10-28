from pydantic import BaseModel, EmailStr, Field, constr


class VerifyResetCodeRequest(BaseModel):
    email: EmailStr = Field(..., description="Email del usuario")
    code: constr(strip_whitespace=True, pattern=r"^\d{6}$") = Field(
        ..., description="Codigo de verificacion de 6 digitos"
    )
