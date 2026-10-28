from pydantic import BaseModel


class ResetPasswordResponse(BaseModel):
    "Respuesta despues de cambiar la contrasena del usuario"
    message:str
    success:bool
