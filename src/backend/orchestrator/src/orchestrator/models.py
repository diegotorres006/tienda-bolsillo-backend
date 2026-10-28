from pydantic import BaseModel


class Body(BaseModel):
    token: str
    wait: float


class Request(BaseModel):
    command_key: str
    command_input: Body


class Response(BaseModel):
    result: str


class Config(BaseModel):
    gitlab_url: str
    project_id: str
    ref: str
    remote_path: str
    local_path: str
    install_file: str
    start_file: str
    service_url: str
    timeout: float
