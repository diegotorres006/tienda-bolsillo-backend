import os
from time import sleep
from subprocess import Popen, PIPE
from fastapi import HTTPException
from typing import Optional, IO
from orchestrator.base_service import BaseService
from orchestrator.models import Body, Response
from orchestrator.stop_service import kill_process


class StartService(BaseService):

    def __call__(self, body: Body) -> Response:
        config = self.main_service.config

        with self.main_service.lock:  # type: Lock
            self.authenticate(config.gitlab_url, body.token, body.wait)

            if self.main_service.process is not None:
                raise HTTPException(
                    status_code=409,
                    detail="Service is already running. Stop it first.",
                )

            try:
                # Capture stderr so .decode() becomes valid
                self.main_service.process = Popen(
                    ["bash", os.path.join(config.local_path, config.start_file)],
                    preexec_fn=os.setsid,
                    stdout=PIPE,
                    stderr=PIPE,
                )
            except Exception as e:
                raise HTTPException(
                    status_code=500,
                    detail=f"Failed to start service: {e}",
                )

            sleep(body.wait)

            proc: Popen = self.main_service.process

            # Check if process exited early
            if proc.poll() is not None:
                stderr: Optional[IO[bytes]] = proc.stderr
                startup_err = (
                    stderr.read().decode("utf-8", errors="replace")
                    if stderr
                    else "Unknown error"
                )

                termination_err = None

                try:
                    kill_process(self.main_service, body.wait)
                except Exception as e:
                    termination_err = str(e)

                if termination_err:
                    message = (
                        f"Service error: {startup_err}. "
                        f"Failed to terminate service: {termination_err}"
                    )
                else:
                    self.main_service.process = None
                    message = f"Failed to start service: {startup_err}"

                raise HTTPException(status_code=500, detail=message)

            return Response(result="Service successfully started.")
