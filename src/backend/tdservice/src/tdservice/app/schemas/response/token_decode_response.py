from typing import Any

from pydantic import BaseModel


class TokenDecodeResponse(BaseModel):
    """Respuesta para inspeccionar claims del JWT y validar versión backend."""

    backend_version: str | None = None
    expected_backend_version: str
    version_matches: bool
    subject: str | None = None
    email: str | None = None
    expires_at_unix: int | None = None
    claims: dict[str, Any]
