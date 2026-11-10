#!/bin/sh
# ============================================================
# Entorno local de Tienda Bolsillo: Postgres poblado + orchestrator
# ============================================================
# La versión anterior invocaba tres .sql que ya no existen en el repo
# (documentacion/esquema_completo_base_datos.sql lo borró el commit 11e474f,
# junto con los dos create_*_user.sql), así que fallaba siempre.
#
# El esquema ahora sale del dump binario + las migraciones que le faltan:
# el dump está congelado en la migración 036 y no se regenera con cada
# cambio, así que todo lo posterior se aplica encima, en orden.
# ============================================================
set -eu

REPO_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
DUMP="$REPO_ROOT/database/schema/tienda_bolsillo_backup.dump"

DB_CONTAINER=mi_app_db
ORCH_CONTAINER=orchestrator
NETWORK=mynetwork
DB_USER=admin
DB_PASS='PostgresSecure123!'
DB_NAME=mi_app_db

# Última migración que el dump ya trae. Si alguien regenera el dump, hay que
# subir este número: el chequeo de abajo avisa si dejó de ser cierto.
DUMP_HASTA=036

export PGPASSWORD="$DB_PASS"
export PAGER=cat

psql_db() {
  psql -h 127.0.0.1 -p 5432 -U "$DB_USER" -d "$DB_NAME" "$@"
}

bajar_todo() {
  echo ""
  echo "Deteniendo contenedores..."
  docker rm -f "$ORCH_CONTAINER" >/dev/null 2>&1 || true
  docker rm -f "$DB_CONTAINER" >/dev/null 2>&1 || true
  docker network rm "$NETWORK" >/dev/null 2>&1 || true
}

# Ctrl+C es una salida normal; un fallo del arranque NO. Si los dos usaran el
# mismo exit, el script diria "todo bien" con la base a medio construir y
# cualquier CI que lo invoque lo daria por bueno.
cleanup() {
  bajar_todo
  exit 0
}
fatal() {
  bajar_todo
  exit 1
}
trap cleanup INT TERM

if [ ! -f "$DUMP" ]; then
  echo "ERROR: no está el dump en $DUMP" >&2
  exit 1
fi

# Arrancar de cero: si quedaron colgados de una corrida anterior, el
# docker run fallaría por nombre duplicado y set -e mataría el script.
docker rm -f "$ORCH_CONTAINER" >/dev/null 2>&1 || true
docker rm -f "$DB_CONTAINER" >/dev/null 2>&1 || true
docker network create "$NETWORK" >/dev/null 2>&1 || true

echo "Levantando PostgreSQL..."
docker run \
  --name "$DB_CONTAINER" \
  --network "$NETWORK" \
  -e POSTGRES_USER="$DB_USER" \
  -e POSTGRES_PASSWORD="$DB_PASS" \
  -e POSTGRES_DB="$DB_NAME" \
  -p 5432:5432 \
  -d postgres:16.11-alpine3.23 >/dev/null

echo "Esperando a que PostgreSQL acepte conexiones..."
intentos=0
while ! pg_isready -h 127.0.0.1 -p 5432 -U "$DB_USER" >/dev/null 2>&1; do
  intentos=$((intentos + 1))
  if [ "$intentos" -gt 60 ]; then
    echo ""
    echo "ERROR: PostgreSQL no respondió en 60s" >&2
    fatal
  fi
  printf "."
  sleep 1
done
echo ""

echo "Restaurando el dump (hasta la migración $DUMP_HASTA)..."
# Los SET de transaction_timeout fallan contra Postgres 16 (es un parámetro de
# la 17): son inofensivos, por eso no se usa --exit-on-error.
pg_restore -h 127.0.0.1 -p 5432 -U "$DB_USER" -d "$DB_NAME" \
  --no-owner --no-privileges "$DUMP" 2>/dev/null || true

# Si el dump se regeneró, aplicar migraciones ya incluidas puede romper: varias
# no son idempotentes (la 043 hace ALTER TYPE ... RENAME).
if ! psql_db -At -c "SELECT to_regclass('usuarios_roles')" | grep -q usuarios_roles; then
  echo "ERROR: el dump no llega a la migración 036 (falta usuarios_roles)." >&2
  echo "       Ajustá DUMP_HASTA en este script." >&2
  fatal
fi
if psql_db -At -c "SELECT 1 FROM information_schema.columns WHERE table_name='ofertas' AND column_name='acepta_pago_local'" | grep -q 1; then
  echo "ERROR: el dump ya incluye la migración 037 o posterior." >&2
  echo "       Ajustá DUMP_HASTA en este script." >&2
  fatal
fi

echo "Aplicando migraciones posteriores a la $DUMP_HASTA..."
# El snapshot incluye usuarios_roles, pero omite las columnas de la 035 y
# los valores administrativos del enum de la 036. Ambas son idempotentes.
for reconciliacion in 035_add_representante_to_clientes.sql 036_add_roles_administrativos.sql; do
  if ! psql_db -q -v ON_ERROR_STOP=1 -f "$REPO_ROOT/database/migrations/$reconciliacion" >/dev/null; then
    echo "ERROR: falló la migración $reconciliacion" >&2
    fatal
  fi
done
aplicadas=0
for f in "$REPO_ROOT"/database/migrations/*.sql; do
  nombre=$(basename "$f")
  numero=${nombre%%_*}
  # Comparación numérica: 037 y superiores. Las duplicadas de número (021, 024,
  # 027, 045) entran las dos, que es lo correcto.
  if [ "$numero" -le "$DUMP_HASTA" ] 2>/dev/null; then
    continue
  fi
  if ! psql_db -q -v ON_ERROR_STOP=1 -f "$f" >/dev/null; then
    echo "ERROR: falló la migración $nombre" >&2
    fatal
  fi
  aplicadas=$((aplicadas + 1))
done
echo "  $aplicadas migraciones aplicadas."

echo "Creando usuarios de prueba..."
psql_db -q -v ON_ERROR_STOP=1 -f "$REPO_ROOT/test/db-tests/create_test_users.sql" >/dev/null

echo "Levantando orchestrator..."
# La imagen vive en un registry privado; sin 'docker login registry.gitlab.com'
# no baja. La base ya quedó lista igual, que es lo que sirve para probar SQL.
if docker run \
     --name "$ORCH_CONTAINER" \
     --network "$NETWORK" \
     -e DB_HOST="$DB_CONTAINER" \
     -p 8083:8083 \
     -p 8082:8082 \
     -d registry.gitlab.com/leo1690/tiendabolsillo/orchestrator:0.0.3 >/dev/null 2>&1; then
  echo "  orchestrator arriba en :8083"
  API_ARRIBA=1
else
  echo "  AVISO: no se pudo levantar el orchestrator (registry privado)."
  echo "         Corré 'docker login registry.gitlab.com' si lo necesitás."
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
