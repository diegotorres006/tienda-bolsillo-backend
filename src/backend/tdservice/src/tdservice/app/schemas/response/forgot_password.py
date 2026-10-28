from pydantic import BaseModel


class ForgotPasswordResponse(BaseModel):
    "Respuesta luego de solicitar el cambio de contrasena"
    message:str