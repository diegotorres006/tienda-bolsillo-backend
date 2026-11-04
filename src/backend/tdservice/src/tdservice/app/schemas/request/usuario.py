from pydantic import BaseModel, EmailStr, Field, field_validator


class UsuarioCreateRequest(BaseModel):
    email: EmailStr
    password: str = Field(..., min_length=8, max_length=128, description="Password entre 8 y 128 caracteres")
    numero_dactilar: str | None = Field(None, max_length=50)
    cuenta_concurrente: bool = False
    acepta_terminos: bool = Field(..., description="Debe aceptar los términos")
    acepta_uso_datos: bool = Field(..., description="Debe aceptar el uso de datos")

    @field_validator("password")
    @classmethod
    def validate_password_content(cls, value: str) -> str:
        if not value.strip():
            raise ValueError("La contraseña no puede contener únicamente espacios.")
        return value
