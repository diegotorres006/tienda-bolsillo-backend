#!/bin/sh
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
COMPOSE_FILE="$SCRIPT_DIR/docker-compose.staging-tls.yml"

: "${STAGING_API_DOMAIN:=api-pruebas.tiendabolsillo.com}"
: "${ACME_EMAIL:=infra@tiendabolsillo.com}"
: "${STAGING_UPSTREAM:=tdservice:8083}"

export STAGING_API_DOMAIN ACME_EMAIL STAGING_UPSTREAM

docker compose -f "$COMPOSE_FILE" config --quiet
docker run --rm \
  -e STAGING_API_DOMAIN \
  -e ACME_EMAIL \
  -e STAGING_UPSTREAM \
  -v "$SCRIPT_DIR/Caddyfile:/etc/caddy/Caddyfile:ro" \
  caddy:2.8.4-alpine caddy validate --config /etc/caddy/Caddyfile

docker compose -f "$COMPOSE_FILE" up -d
echo "Caddy staging TLS activo para https://$STAGING_API_DOMAIN -> $STAGING_UPSTREAM"
