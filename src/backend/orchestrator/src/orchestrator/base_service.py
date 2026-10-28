from fastapi import HTTPException
from gitlab import Gitlab
from orchestrator.external_service import ExternalService


class BaseService:
    main_service: ExternalService

    def __init__(self, main_service: ExternalService):
        self.main_service = main_service

    def authenticate(self, gitlab_url: str, token: str, wait: float) -> Gitlab:
        try:
            gl = Gitlab(gitlab_url, private_token=token, timeout=wait)
            gl.auth()
            return gl
        except Exception as e:
            raise HTTPException(
                status_code=401, detail=f"GitLab authentication failed: {e}"
            )
