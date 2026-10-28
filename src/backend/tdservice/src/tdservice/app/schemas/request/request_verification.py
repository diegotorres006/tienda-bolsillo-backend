from typing import Any

from pydantic import BaseModel


class RequestVerificationRequest(BaseModel):
    user_data: dict[str, Any]