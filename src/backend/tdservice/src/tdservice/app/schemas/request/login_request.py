from typing import Literal

from pydantic import BaseModel, EmailStr


class LoginRequest(BaseModel):
    """
    DTO de entrada para el proceso de inicio de sesión.

    Este modelo representa los datos enviados por el usuario
    cuando intenta iniciar sesión en el sistema. Valida automáticamente
    el formato del correo electrónico y que la contraseña esté presente.

    Atributos:
        email (EmailStr): Correo electrónico del usuario que intenta autenticarse.
        password (str): Contraseña en texto plano ingresada por el usuario.
        origen: "app" (default) revoca sesiones previas si cuenta_concurrente
            es False, igual que hoy. "pago_web" es para el login que hace
            tiendabolsillo.com al comprar/renovar una suscripción -- nunca
            revoca, para no cerrarle la sesión del celular a un proveedor
            que solo fue a pagar y va a volver a la app.
        device_id: UUID estable de esta instalación (mismo valor que ya usa
            el cliente para FCM). None en "pago_web", que no es la app.
            Se usa para el tope de 3 sesiones concurrentes por cuenta.
    """

    email: EmailStr
    password: str
    origen: Literal["app", "pago_web"] = "app"
    device_id: str | None = None
