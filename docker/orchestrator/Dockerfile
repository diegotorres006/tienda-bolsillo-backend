# ---- Dockerfile (minimal, venv-based) ----
FROM python:3.12-slim

ENV ORCHESTRATOR_PORT=8083 \
    SERVER_IP=0.0.0.0

COPY src/backend/orchestrator /tmp/orchestrator
RUN pip install --no-cache-dir /tmp/orchestrator && rm -rf /tmp/orchestrator

EXPOSE ${ORCHESTRATOR_PORT}

CMD uvicorn orchestrator:app --host ${SERVER_IP} --port ${ORCHESTRATOR_PORT} --workers 1

# To build image
# docker build -t registry.gitlab.com/leo1690/tiendabolsillo/orchestrator:0.0.3 -f docker/orchestrator/Dockerfile .

# To run the image as background service:
# docker run -d -p 8083:8083 registry.gitlab.com/leo1690/tiendabolsillo/orchestrator:0.0.3
# To run in iterative mode
# docker run -it -p 8083:8083 registry.gitlab.com/leo1690/tiendabolsillo/orchestrator:0.0.3
