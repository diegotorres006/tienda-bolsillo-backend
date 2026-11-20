#!/bin/sh
# ============================================================
# Entorno local descartable: esquema, catálogos, usuarios ficticios
# y Orchestrator opcional desde una imagen local.
# ============================================================
set -eu

REPO_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
BASELINE="$REPO_ROOT/database/schema/esquema-base-antes-de-037.sql"
DUMP="${TB_TEST_DUMP:-}"
MIGRATIONS="$REPO_ROOT/database/migrations"

DB_CONTAINER=mi_app_db
ORCH_CONTAINER=orchestrator
NETWORK=tb-local-$$
DB_USER=admin
DB_PASS='PostgresSecure123!'
DB_NAME=mi_app_db

source="${DUMP:-$BASELINE}"
if [ ! -r "$source" ] || [ ! -f "$source" ]; then
  echo "ERROR: no se puede leer el esquema inicial: $source" >&2
  exit 1
fi

# Los archivos con un prefijo repetido se aplican todos, pero no se permiten huecos.
esperada=34
for f in "$MIGRATIONS"/[0-9][0-9][0-9]_*.sql; do
  [ -f "$f" ] || continue
  nombre=${f##*/}
  numero=${nombre%%_*}
  [ "$numero" -ge "$esperada" ] || continue
  if [ "$numero" -ne "$esperada" ]; then
    printf 'ERROR: falta la migración %03d.\n' "$esperada" >&2
    exit 1
  fi
  esperada=$((esperada + 1))
done
if [ "$esperada" -le 126 ]; then
  printf 'ERROR: falta la migración %03d.\n' "$esperada" >&2
  exit 1
fi

if [ -n "${DOCKER_CONTEXT:-}" ]; then
  endpoint=$(docker context inspect "$DOCKER_CONTEXT" --format '{{.Endpoints.docker.Host}}')
else
  endpoint="${DOCKER_HOST:-$(docker context inspect --format '{{.Endpoints.docker.Host}}')}"
fi
case "$endpoint" in
  unix:///*|npipe:////./pipe/*) ;;
  *) echo "ERROR: el entorno de pruebas requiere un motor Docker local." >&2; exit 1 ;;
esac
unset DOCKER_CONTEXT DOCKER_HOST

docker_local() {
  docker --host "$endpoint" "$@"
}

psql_db() {
  docker_local exec -i "$db_id" psql -X -U "$DB_USER" -d "$DB_NAME" "$@"
}

apply_sql() {
  psql_db -q -v ON_ERROR_STOP=1 -f - < "$1" >/dev/null
}

db_id=
orch_id=
network_id=
cleanup() {
  if [ -n "$orch_id" ]; then docker_local rm -fv "$orch_id" >/dev/null 2>&1 || true; fi
  if [ -n "$db_id" ]; then docker_local rm -fv "$db_id" >/dev/null 2>&1 || true; fi
  if [ -n "$network_id" ]; then docker_local network rm "$network_id" >/dev/null 2>&1 || true; fi
}
trap cleanup 0
trap 'exit 0' INT TERM

# Separar create y start conserva el ID propio incluso si el puerto está ocupado.
network_id=$(docker_local network create "$NETWORK")

echo "Levantando PostgreSQL..."
db_id=$(docker_local create --pull=never \
  --name "$DB_CONTAINER" \
  --network "$NETWORK" \
  -e POSTGRES_USER="$DB_USER" \
  -e POSTGRES_PASSWORD="$DB_PASS" \
  -e POSTGRES_DB="$DB_NAME" \
  -p 127.0.0.1:5432:5432 \
  postgres:17)
docker_local start "$db_id" >/dev/null

echo "Esperando a que PostgreSQL acepte conexiones..."
intentos=0
while ! docker_local exec "$db_id" pg_isready -h 127.0.0.1 -U "$DB_USER" -d "$DB_NAME" >/dev/null 2>&1; do
  intentos=$((intentos + 1))
  if [ "$intentos" -gt 60 ]; then
    echo ""
    echo "ERROR: PostgreSQL no respondió en 60s" >&2
    exit 1
  fi
  printf "."
  sleep 1
done
echo ""

if [ -n "$DUMP" ]; then
  echo "Restaurando solo el esquema del respaldo indicado en TB_TEST_DUMP..."
  docker_local exec -i "$db_id" pg_restore -U "$DB_USER" -d "$DB_NAME" \
    --schema-only --no-owner --no-privileges --single-transaction --exit-on-error < "$DUMP"
else
  echo "Cargando la estructura base anterior a la migración 037..."
  psql_db -q -v ON_ERROR_STOP=1 --single-transaction -f - < "$BASELINE" >/dev/null
fi

# Algunas migraciones no son reejecutables: comprobar el punto de partida.
roles=$(psql_db -At -v ON_ERROR_STOP=1 -c "SELECT to_regclass('usuarios_roles')")
if [ "$roles" != usuarios_roles ]; then
  echo "ERROR: al esquema inicial le falta usuarios_roles." >&2
  exit 1
fi
baseline=$(psql_db -At -v ON_ERROR_STOP=1 -c "SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='ofertas' AND column_name='acepta_pago_local'")
if [ "$baseline" != '' ]; then
  echo "ERROR: el esquema inicial ya incluye la migración 037 o posterior." >&2
  exit 1
fi

echo "Aplicando migraciones desde la 034..."
# El snapshot incluye usuarios_roles, pero necesita reconciliar los cambios 034–036.
aplicadas=0
for f in "$MIGRATIONS"/[0-9][0-9][0-9]_*.sql; do
  [ -f "$f" ] || continue
  nombre=${f##*/}
  numero=${nombre%%_*}
  [ "$numero" -ge 34 ] || continue
  if [ "$numero" = 069 ]; then
    apply_sql "$REPO_ROOT/database/seeders/001_populate_ecuador_locations.sql"
  fi
  if ! apply_sql "$f"; then
    echo "ERROR: falló la migración $nombre" >&2
    exit 1
  fi
  aplicadas=$((aplicadas + 1))
done
echo "  $aplicadas migraciones aplicadas."

# Reemplazar los bancos de la migración 065 solo en la base descartable sin cuentas.
psql_db -q -v ON_ERROR_STOP=1 -c "
  DO \$\$ BEGIN IF EXISTS(SELECT 1 FROM cuentas) THEN
    RAISE EXCEPTION 'Hay cuentas: no reemplazar bancos';
  END IF; END \$\$; DELETE FROM bancos;" >/dev/null
apply_sql "$REPO_ROOT/database/seeders/002_populate_banks_table.sql"

# Las relaciones a proveedores del seeder no corresponden a una base vacía.
category_sql=$(awk '
  { sql = sql $0 "\n" }
  END {
    if (!match(tolower(sql), /(^|\n)[[:blank:]]*insert[[:space:]]+into[[:space:]]+proveedor_categoria[[:space:]]*\(/)) exit 1
    printf "%s", substr(sql, 1, RSTART - 1)
  }
' "$REPO_ROOT/database/seeders/003_populate_sector_and_category_tables.sql") || {
  echo "ERROR: cambió la estructura del seeder de categorías." >&2
  exit 1
}
printf '%s\n' "$category_sql" | psql_db -q -v ON_ERROR_STOP=1 -1 -f - >/dev/null
apply_sql "$REPO_ROOT/database/seeders/004_parametros_sistema.sql"
apply_sql "$REPO_ROOT/database/seeders/005_activar_categorias_productos.sql"

echo "Creando usuarios de prueba..."
apply_sql "$REPO_ROOT/test/db-tests/create_test_users.sql"

echo "Levantando orchestrator..."
if orch_id=$(docker_local create --pull=never \
     --name "$ORCH_CONTAINER" \
     --network "$NETWORK" \
     -e DB_HOST="$DB_CONTAINER" \
     -p 127.0.0.1:8083:8083 \
     -p 127.0.0.1:8082:8082 \
     registry.gitlab.com/leo1690/tiendabolsillo/orchestrator:0.0.3 2>/dev/null) &&
     docker_local start "$orch_id" >/dev/null 2>&1; then
  echo "  orchestrator arriba en :8083"
  API_ARRIBA=1
else
  echo "  AVISO: Orchestrator no disponible localmente; no se descargó ninguna imagen."
  echo "         La base queda igual, lista para usar."
  API_ARRIBA=0
fi

cat <<EOF

============================================================
Entorno listo.

  Postgres   127.0.0.1:5432  ($DB_NAME / $DB_USER / $DB_PASS)

  Usuarios de prueba (contraseña: Test1234!)
    cliente@test.local     CLIENTE_FINAL, nivel N1_APROBADO
    proveedor@test.local   PROVEEDOR, local ubicado en el centro de Cuenca

Ctrl+C para bajar todo.
============================================================
EOF

if [ "$API_ARRIBA" = "1" ]; then
  echo "Probar el login desde otra terminal:"
  echo "  curl -X POST http://127.0.0.1:8083/auth/login \\"
  echo "    -H 'Content-Type: application/json' \\"
  echo "    -d '{\"email\":\"cliente@test.local\",\"password\":\"Test1234!\"}'"
  echo ""
fi

while true; do
  sleep 1
done
