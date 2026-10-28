#!/usr/bin/env bash

# Internally the orchestrator forwards the messages through the port 8083
uv run uvicorn tdservice:app --host 127.0.0.1 --port 8082 --workers 1
