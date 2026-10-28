from pydantic import BaseModel, EmailStr


class ForgotPasswordRequest(BaseModel):
    "Solicitud para iniciar el cambio de contrasena"
    email:EmailStr

