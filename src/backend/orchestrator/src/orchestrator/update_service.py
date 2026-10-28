import os
from shutil import rmtree
from base64 import b64decode
from subprocess import run
from fastapi import HTTPException
from gitlab.v4.objects import Project
from orchestrator.base_service import BaseService
from orchestrator.models import Body, Response, Config


def _ensure_repo_dir_clean(path: str):
    if os.path.exists(path):
        rmtree(path, ignore_errors=True)
    os.makedirs(path, exist_ok=True)


def _write_file_contents(
    local_dir: str, start_path: str, item_path: str, content: bytes
) -> None:
    base = os.path.abspath(local_dir)
    dest_path = os.path.abspath(
        os.path.join(local_dir, os.path.relpath(item_path, start=start_path))
    )
    if os.path.commonpath([base, dest_path]) != base:
        raise RuntimeError(f"File path is outside local_dir: {item_path}")
    os.makedirs(os.path.dirname(dest_path), exist_ok=True)
    with open(dest_path, "wb") as f:
        f.write(content)


def _download_repository_tree(
    project: Project, ref: str, repo_dir: str, start_path: str, parent_path: str
) -> None:
    items = project.repository_tree(path=parent_path, ref=ref, all=True)
    for item in items:
        item_type = item.get("type")
        item_path = item.get("path")
        if item_type == "tree":
            _download_repository_tree(project, ref, repo_dir, start_path, item_path)
        elif item_type == "blob":
            file_obj = project.files.get(file_path=item_path, ref=ref)
            content_bytes = b64decode(file_obj.content)
            _write_file_contents(repo_dir, start_path, item_path, content_bytes)


def _run_command(cmd: list[str], wait: float) -> str:
    result = run(cmd, capture_output=True, text=True, timeout=wait)
    if result.returncode == 0:
        return result.stdout.strip()
    raise RuntimeError(
        f"Command failed with code {result.returncode}: {result.stderr.strip()}"
    )


class UpdateService(BaseService):

    def __call__(self, body: Body) -> Response:
        config: Config = self.main_service.config
        with self.main_service.lock:
            gl = self.authenticate(config.gitlab_url, body.token, body.wait)

            if self.main_service.process is not None:
                raise HTTPException(
                    status_code=409,
                    detail="Service is already running. Stop it before updating.",
                )

            try:
                project = gl.projects.get(config.project_id)
            except Exception as e:
                raise HTTPException(
                    status_code=404,
                    detail=f"Project '{config.project_id}' not found: {e}",
                )

            try:
                _ensure_repo_dir_clean(config.local_path)
            except Exception as e:
                raise HTTPException(
                    status_code=500, detail=f"Unable to clean repository directory: {e}"
                )

            try:
                _download_repository_tree(
                    project,
                    config.ref,
                    config.local_path,
                    config.remote_path.lstrip("/"),
                    config.remote_path.lstrip("/"),
                )
            except Exception as e:
                raise HTTPException(
                    status_code=502, detail=f"Repository download failed: {e}"
                )

            try:
                result = _run_command(
                    ["bash", os.path.join(config.local_path, config.install_file)],
                    body.wait,
                )
                return Response(result=result)
            except Exception as e:
                raise HTTPException(
                    status_code=500, detail=f"Update script execution failed: {e}"
                )
