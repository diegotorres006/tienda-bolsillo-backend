from json import load
from threading import Lock
from subprocess import Popen
from typing import Optional
from importlib import resources
from orchestrator.models import Config


def _load_config(config_path: str) -> Config:
    with resources.files(__package__).joinpath(config_path).open(
        "r", encoding="utf-8"
    ) as f:
        data = load(f)

    return Config(**data)


class ExternalService:
    lock: Lock
    process: Optional[Popen]
    config: Config

    def __init__(self, config_path: str):
        self.process = None
        self.lock = Lock()
        self.config = _load_config(config_path)
