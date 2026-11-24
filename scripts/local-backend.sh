#!/bin/sh
# Levanta en un comando PostgreSQL 17 + tdservice en http://127.0.0.1:8082
# para desarrolladores frontend/backend en Linux, macOS o WSL.
set -eu

REPO_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
COMPOSE_FILE="$REPO_ROOT/docker-compose.local.yml"
ACTION="${1:-up}"

python3 "$REPO_ROOT/scripts/ensure_local_env.py" >/dev/null

case "$ACTION" in
  --validate-only)
    docker compose -f "$COMPOSE_FILE" config --quiet
    echo "Entorno Compose local valido."
    exit 0
    ;;
  --stop)
    docker compose -f "$COMPOSE_FILE" down
    exit 0
    ;;
  --reset)
    docker compose -f "$COMPOSE_FILE" down -v
    ;;
  up|--up)
    ;;
  *)
    echo "Uso: $0 [up|--reset|--stop|--validate-only]" >&2
    exit 1
    ;;
esac

docker compose -f "$COMPOSE_FILE" up -d --build

i=0
while [ "$i" -lt 30 ]; do
  if python3 -c "import urllib.request,json; d=json.loads(urllib.request.urlopen('http://127.0.0.1:8082/api/health',timeout=2).read()); raise SystemExit(0 if d.get('ok') else 1)" 2>/dev/null; then
    echo "Backend local operativo en http://127.0.0.1:8082/docs"
    echo "Admin local: admin.local@tiendabolsillo.com / AdminLocal123!"
    echo "Frontend web: pnpm dev:local"
    exit 0
  fi
  i=$((i + 1))
  sleep 2
done

echo "ERROR: tdservice no respondio /api/health en http://127.0.0.1:8082" >&2
exit 1
