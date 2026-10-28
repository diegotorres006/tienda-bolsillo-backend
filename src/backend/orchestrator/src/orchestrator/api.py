from fastapi import FastAPI, HTTPException, Request as FastAPIRequest
from fastapi.responses import Response as FastAPIResponse
from typing import Dict, Callable
from httpx import AsyncClient, HTTPError

from orchestrator.models import Request, Body, Response
from orchestrator.external_service import ExternalService
from orchestrator.update_service import UpdateService
from orchestrator.stop_service import StopService
from orchestrator.start_service import StartService

CONFIG_PATH = "config.json"
CHILD_SERVICE = ExternalService(CONFIG_PATH)

SERVICES: Dict[str, Callable[[Body], Response]] = {
    "UPDATE": UpdateService(CHILD_SERVICE),
    "STOP": StopService(CHILD_SERVICE),
    "START": StartService(CHILD_SERVICE),
}

app = FastAPI(title="Service Bootstrap", version="0.0.3")


@app.post("/orchestrate", response_model=Response)
async def run_command(req: Request):
    svc = SERVICES.get(req.command_key)
    if svc is None:
        raise HTTPException(status_code=400, detail="Invalid command_key provided.")
    return svc(req.command_input)


@app.api_route("/{full_path:path}", methods=["GET", "POST", "PUT", "PATCH", "DELETE"])
async def proxy(full_path: str, request: FastAPIRequest):
    config = CHILD_SERVICE.config
    target_url = f"{config.service_url}/{full_path}"
    try:
        body = await request.body()
        headers = {k: v for k, v in request.headers.items() if k.lower() != "host"}

        async with AsyncClient(timeout=config.timeout) as client:
            forwarded = await client.request(
                method=request.method,
                url=target_url,
                content=body,
                headers=headers,
                params=request.query_params,
            )

    except HTTPError as exc:
        # Network / protocol failures only
        raise HTTPException(status_code=502, detail=f"Proxy error: {str(exc)}")

    except Exception as exc:
        # Unexpected internal issues only
        raise HTTPException(status_code=500, detail=f"Internal proxy error: {str(exc)}")

    # Forward downstream response exactly as-is
    return FastAPIResponse(
        content=forwarded.content,
        status_code=forwarded.status_code,
        headers=dict(forwarded.headers),
    )
