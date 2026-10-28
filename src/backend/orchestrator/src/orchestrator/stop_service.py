import os
import signal
from subprocess import TimeoutExpired
from fastapi import HTTPException
from orchestrator.base_service import BaseService
from orchestrator.models import Body, Response
from orchestrator.external_service import ExternalService


def kill_process(main_service: ExternalService, wait: float) -> None:
    if not main_service.process:
        return

    proc = main_service.process
    try:
        if hasattr(os, "getpgid"):
            pgid = os.getpgid(proc.pid)
            os.killpg(pgid, signal.SIGTERM)
        else:
            proc.terminate()

        try:
            proc.wait(wait)
        except TimeoutExpired:
            pass

        if proc.poll() is None:
            if hasattr(signal, "SIGKILL") and hasattr(os, "killpg"):
                try:
                    os.killpg(pgid, signal.SIGKILL)
                except (ProcessLookupError, PermissionError, OSError):
                    pass
            else:
                proc.kill()
    except (ProcessLookupError, PermissionError, OSError):
        return


class StopService(BaseService):

    def __call__(self, body: Body) -> Response:
        config = self.main_service.config
        with self.main_service.lock:
            self.authenticate(config.gitlab_url, body.token, body.wait)
            try:
                kill_process(self.main_service, body.wait)
            except Exception as e:
                raise HTTPException(
                    status_code=500, detail=f"Failed to terminate process: {e}"
                )

            self.main_service.process = None
            return Response(result="Service successfully stopped.")
