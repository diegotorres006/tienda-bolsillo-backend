#!/bin/sh
# Inicializa PostgreSQL 17 local en Docker Compose con el esquema base,
# migraciones 034..126+, catálogos y usuarios ficticios de prueba.
set -eu

REPO_DIR="${TB_REPO_DIR:-/repo}"
BASELINE="$REPO_DIR/database/schema/esquema-base-antes-de-037.sql"
MIGRATIONS="$REPO_DIR/database/migrations"
SEEDERS="$REPO_DIR/database/seeders"
TEST_USERS="$REPO_DIR/test/db-tests/create_test_users.sql"

run_local_db_init() {
  if [ ! -r "$BASELINE" ]; then
    echo "ERROR: falta $BASELINE" >&2
    return 1
  fi

  esperada=34
  for f in "$MIGRATIONS"/[0-9][0-9][0-9]_*.sql; do
    [ -f "$f" ] || continue
    nombre=${f##*/}
    numero=${nombre%%_*}
    [ "$numero" -ge "$esperada" ] || continue
    if [ "$numero" -ne "$esperada" ]; then
      printf 'ERROR: falta la migracion %03d.\n' "$esperada" >&2
      return 1
    fi
    esperada=$((esperada + 1))
  done
  if [ "$esperada" -le 126 ]; then
    printf 'ERROR: falta la migracion %03d.\n' "$esperada" >&2
    return 1
  fi

  echo "Cargando estructura base anterior a 037..."
  psql -X -v ON_ERROR_STOP=1 --single-transaction --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" -f "$BASELINE" >/dev/null

  echo "Aplicando migraciones 034+..."
  for f in "$MIGRATIONS"/[0-9][0-9][0-9]_*.sql; do
    [ -f "$f" ] || continue
    nombre=${f##*/}
    numero=${nombre%%_*}
    [ "$numero" -ge 34 ] || continue
    if [ "$numero" = 069 ]; then
      psql -X -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" -f "$SEEDERS/001_populate_ecuador_locations.sql" >/dev/null
    fi
    psql -X -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" -f "$f" >/dev/null
  done

  echo "Cargando catalogos y usuarios de prueba..."
  psql -X -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" -c "
    DO \$\$ BEGIN IF EXISTS(SELECT 1 FROM cuentas) THEN
      RAISE EXCEPTION 'Hay cuentas: no reemplazar bancos';
    END IF; END \$\$; DELETE FROM bancos;" >/dev/null
  psql -X -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" -f "$SEEDERS/002_populate_banks_table.sql" >/dev/null

  awk '
    { sql = sql $0 "\n" }
    END {
      if (!match(tolower(sql), /(^|\n)[[:blank:]]*insert[[:space:]]+into[[:space:]]+proveedor_categoria[[:space:]]*\(/)) exit 1
      printf "%s", substr(sql, 1, RSTART - 1)
    }
  ' "$SEEDERS/003_populate_sector_and_category_tables.sql" | psql -X -v ON_ERROR_STOP=1 --single-transaction --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" -f - >/dev/null

  psql -X -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" -f "$SEEDERS/004_parametros_sistema.sql" >/dev/null
  psql -X -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" -f "$SEEDERS/005_activar_categorias_productos.sql" >/dev/null
  psql -X -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" -f "$TEST_USERS" >/dev/null
  echo "Base PostgreSQL local inicializada correctamente."
}

run_local_db_init
