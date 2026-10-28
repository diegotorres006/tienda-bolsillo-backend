from pydantic import BaseModel


class LoginResponse(BaseModel):
    """
    DTO de salida para la respuesta de inicio de sesión.

    Atributos:
        access_token: JWT de acceso de corta duración.
        refresh_token: JWT de refresco de larga duración (default 7 días).
        token_type: Tipo del token, 'bearer'.
        user_id: ID del usuario autenticado.
        access_token_expires_in: Segundos hasta que expira el access token.
        cuenta_reactivada: True si este login sacó a la cuenta de una
            suspensión voluntaria. La app lo usa para avisarle al usuario que
            su cuenta volvió a estar activa, en vez de entrar en silencio.
    """

    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    user_id: int | None = None
    access_token_expires_in: int
    cuenta_reactivada: bool = False
