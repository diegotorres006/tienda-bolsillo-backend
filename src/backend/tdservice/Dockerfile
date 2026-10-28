FROM astral/uv:python3.12-bookworm-slim AS builder
WORKDIR /app

ENV UV_COMPILE_BYTECODE=1 \
  UV_LINK_MODE=copy \
  UV_PYTHON_DOWNLOADS=never


COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev --no-install-project


COPY src ./src
RUN uv sync --frozen --no-dev --no-editable

FROM python:3.12-slim
WORKDIR /app

ENV PATH="/app/.venv/bin:$PATH"

RUN adduser --disabled-password --gecos "" appuser


COPY --from=builder /app/.venv /app/.venv


RUN mkdir -p /app/uploads && chown -R appuser:appuser /app


ENV UPLOADS_BASE_DIR=/app/uploads

USER appuser

EXPOSE 8083

CMD ["sh", "-c", "uvicorn tdservice:app --host 0.0.0.0 --port 8083 --workers ${WORKERS:-1}"]
