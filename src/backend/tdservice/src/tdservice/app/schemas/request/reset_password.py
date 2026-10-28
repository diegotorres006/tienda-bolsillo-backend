
from pydantic import BaseModel, EmailStr, constr


class ResetPasswordRequest(BaseModel):
    "Solicitud para cambiar la contrasena del usuario usando código de verificación"
    email: EmailStr | None = None
    code: constr(strip_whitespace=True, pattern=r"^\d{6}$")
    new_password: constr(min_length=6)
