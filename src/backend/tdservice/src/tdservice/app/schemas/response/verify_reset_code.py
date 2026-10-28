from pydantic import BaseModel


class VerifyResetCodeResponse(BaseModel):
    message: str
    valid: bool
