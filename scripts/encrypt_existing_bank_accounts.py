"""
Migra en el lugar las cuentas bancarias heredadas en texto plano (previas a las
migraciones 110 y 111) hacia las columnas cifradas con AES-256-GCM + HMAC-SHA256,
conservando intactas todas las filas de `cuentas`, `transferencias`, `documentos`
y `solicitudes_actualizacion_identidad`.
"""

from __future__ import annotations

import argparse
import os
from pathlib import Path
import sys

from dotenv import load_dotenv
import psycopg


def _load_crypto():
    backend_src = Path(__file__).resolve().parents[1] / "src" / "backend" / "tdservice" / "src"
    if str(backend_src) not in sys.path:
        sys.path.insert(0, str(backend_src))
    from tdservice.app.utils.crypto import encrypt_value, hash_for_lookup

    return encrypt_value, hash_for_lookup


def _connect_db(db_name_override: str | None) -> psycopg.Connection:
    host = os.getenv("POSTGRES_HOST") or os.getenv("DB_HOST") or "127.0.0.1"
    port = os.getenv("POSTGRES_PORT") or os.getenv("DB_PORT") or "5432"
    dbname = db_name_override or os.getenv("POSTGRES_DB") or os.getenv("DB_NAME") or "mi_app_db"
    user = os.getenv("POSTGRES_USER") or os.getenv("DB_USER")
    password = os.getenv("POSTGRES_PASSWORD") or os.getenv("DB_PASSWORD")
    if not user:
        raise RuntimeError("Falta DB_USER / POSTGRES_USER en el entorno.")
    return psycopg.connect(host=host, port=port, dbname=dbname, user=user, password=password)


def migrate_plaintext_bank_accounts(conn: psycopg.Connection) -> dict[str, int]:
    encrypt_value, hash_for_lookup = _load_crypto()
    encrypted_rows = 0

    with conn.cursor() as cur:
        cur.execute(
            """
            SELECT column_name
            FROM information_schema.columns
            WHERE table_schema = 'public' AND table_name = 'cuentas'
            """
        )
        cols = {row[0] for row in cur.fetchall()}

        has_plain_num = "numero_cuenta" in cols
        has_plain_titular = "nombre_titular" in cols
        has_plain_ci = "ci_ruc" in cols

        if not (has_plain_num or has_plain_titular or has_plain_ci):
            return {"migrated": 0, "skipped_already_encrypted": 1}

        if has_plain_num:
            cur.execute("ALTER TABLE cuentas ADD COLUMN IF NOT EXISTS numero_cuenta_encrypted VARCHAR(255)")
            cur.execute("ALTER TABLE cuentas ADD COLUMN IF NOT EXISTS numero_cuenta_hash VARCHAR(64)")
        if has_plain_titular:
            cur.execute("ALTER TABLE cuentas ADD COLUMN IF NOT EXISTS nombre_titular_encrypted VARCHAR(255)")
        if has_plain_ci:
            cur.execute("ALTER TABLE cuentas ADD COLUMN IF NOT EXISTS ci_ruc_encrypted VARCHAR(100)")

        select_cols = ["id"]
        if has_plain_num:
            select_cols.append("numero_cuenta")
        if has_plain_titular:
            select_cols.append("nombre_titular")
        if has_plain_ci:
            select_cols.append("ci_ruc")

        cur.execute(f"SELECT {', '.join(select_cols)} FROM cuentas ORDER BY id")
        rows = cur.fetchall()

        for row in rows:
            idx = 0
            cuenta_id = row[idx]
            idx += 1
            updates: list[str] = []
            params: dict[str, object] = {"id": cuenta_id}

            if has_plain_num:
                raw_num = str(row[idx])
                idx += 1
                updates.append("numero_cuenta_encrypted = COALESCE(numero_cuenta_encrypted, %(num_enc)s)")
                updates.append("numero_cuenta_hash = COALESCE(numero_cuenta_hash, %(num_hash)s)")
                params["num_enc"] = encrypt_value(raw_num)
                params["num_hash"] = hash_for_lookup(raw_num)

            if has_plain_titular:
                raw_titular = str(row[idx])
                idx += 1
                updates.append("nombre_titular_encrypted = COALESCE(nombre_titular_encrypted, %(tit_enc)s)")
                params["tit_enc"] = encrypt_value(raw_titular)

            if has_plain_ci:
                raw_ci = str(row[idx])
                updates.append("ci_ruc_encrypted = COALESCE(ci_ruc_encrypted, %(ci_enc)s)")
                params["ci_enc"] = encrypt_value(raw_ci)

            if updates:
                cur.execute(f"UPDATE cuentas SET {', '.join(updates)} WHERE id = %(id)s", params)
                encrypted_rows += 1

        if has_plain_num:
            cur.execute("ALTER TABLE cuentas ALTER COLUMN numero_cuenta_encrypted SET NOT NULL")
            cur.execute("ALTER TABLE cuentas ALTER COLUMN numero_cuenta_hash SET NOT NULL")
            cur.execute(
                """
                DO $$
                BEGIN
                    IF NOT EXISTS (
                        SELECT 1 FROM pg_constraint WHERE conname = 'cuentas_numero_cuenta_hash_key'
                    ) THEN
                        ALTER TABLE cuentas ADD CONSTRAINT cuentas_numero_cuenta_hash_key UNIQUE (numero_cuenta_hash);
                    END IF;
                END $$;
                """
            )
            cur.execute("ALTER TABLE cuentas DROP COLUMN IF EXISTS numero_cuenta")

        if has_plain_titular:
            cur.execute("ALTER TABLE cuentas ALTER COLUMN nombre_titular_encrypted SET NOT NULL")
            cur.execute("ALTER TABLE cuentas DROP COLUMN IF EXISTS nombre_titular")

        if has_plain_ci:
            cur.execute("ALTER TABLE cuentas ALTER COLUMN ci_ruc_encrypted SET NOT NULL")
            cur.execute("ALTER TABLE cuentas DROP COLUMN IF EXISTS ci_ruc")

    conn.commit()
    return {"migrated": encrypted_rows, "skipped_already_encrypted": 0}


def main() -> int:
    parser = argparse.ArgumentParser(description="Cifra en el lugar las cuentas bancarias heredadas.")
    parser.add_argument(
        "--env-file",
        default=str(Path(__file__).resolve().parents[1] / "src" / "backend" / "tdservice" / "staging.env"),
    )
    parser.add_argument("--db-name", default=None)
    args = parser.parse_args()

    if args.env_file and Path(args.env_file).exists():
        load_dotenv(args.env_file, override=False)

    with _connect_db(args.db_name) as conn:
        stats = migrate_plaintext_bank_accounts(conn)
    print(f"encrypt_existing_bank_accounts completed: {stats}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
