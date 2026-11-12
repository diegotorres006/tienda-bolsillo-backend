-- ============================================================
-- MIGRACIÓN 110 - Cifrar numero_cuenta (cuentas bancarias)
-- ============================================================
-- cuentas.numero_cuenta se guardaba en texto plano. Se reemplaza por:
--   - numero_cuenta_encrypted: AES-256-GCM (utils/crypto.py), nonce
--     aleatorio -- la misma cuenta produce un valor cifrado distinto cada
--     vez, así que ni siquiera se puede correlacionar qué filas comparten
--     número mirando la columna.
--   - numero_cuenta_hash: HMAC-SHA256 determinístico (clave separada del
--     cifrado) -- mantiene el UNIQUE y permite seguir buscando por
--     igualdad sin poder revertir al valor original desde un dump.
--
-- El valor cifrado se calcula en la aplicación (Python), no se puede
-- calcular desde SQL puro -- así que no hay forma de migrar en el lugar
-- las filas existentes. Esto es aceptable ahora mismo porque el VPS solo
-- tiene datos de pruebas internas (confirmado explícitamente antes de
-- escribir esta migración, no es una decisión unilateral).
--
-- Efecto en cascada de vaciar `cuentas`:
--   - documentos.cuenta_id se pone en NULL (es nullable, no hace falta
--     borrar el documento en sí, solo el vínculo a la cuenta vieja).
--   - solicitudes_actualizacion_identidad.cuenta_id se pone en NULL por
--     el mismo motivo (nullable, migración 099).
--   - transferencias se borra por completo: cuenta_destino_id es NOT NULL,
--     no se puede simplemente desvincular una transferencia de su cuenta
--     destino.
--
-- Es re-ejecutable: la limpieza y el borrado en cascada solo corren si
-- detectan que la columna `numero_cuenta` todavía existe (o sea, que esta
-- migración no se aplicó todavía).
-- ============================================================

BEGIN;

DO $$
DECLARE
    row_count BIGINT;
BEGIN
    IF EXISTS (
        SELECT 1 FROM information_schema.columns
         WHERE table_schema = 'public' AND table_name = 'cuentas' AND column_name = 'numero_cuenta'
    ) THEN
        SELECT COUNT(*) INTO row_count FROM cuentas;
        IF row_count > 0 THEN
            RAISE EXCEPTION
                'cuentas contiene % registros en texto plano. Ejecuta primero scripts/encrypt_existing_bank_accounts.py para cifrar sin borrar cuentas ni transferencias.',
                row_count;
        END IF;
    END IF;
END $$;

ALTER TABLE cuentas
    ADD COLUMN IF NOT EXISTS numero_cuenta_encrypted VARCHAR(255);

ALTER TABLE cuentas
    ADD COLUMN IF NOT EXISTS numero_cuenta_hash VARCHAR(64);

ALTER TABLE cuentas
    ALTER COLUMN numero_cuenta_encrypted SET NOT NULL;

ALTER TABLE cuentas
    ALTER COLUMN numero_cuenta_hash SET NOT NULL;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
         WHERE conname = 'cuentas_numero_cuenta_hash_key'
    ) THEN
        ALTER TABLE cuentas
            ADD CONSTRAINT cuentas_numero_cuenta_hash_key UNIQUE (numero_cuenta_hash);
    END IF;
END $$;

ALTER TABLE cuentas DROP COLUMN IF EXISTS numero_cuenta;

COMMENT ON COLUMN cuentas.numero_cuenta_encrypted IS
    'AES-256-GCM (utils/crypto.py). Reemplaza a numero_cuenta (texto plano) de antes de la migración 110.';
COMMENT ON COLUMN cuentas.numero_cuenta_hash IS
    'HMAC-SHA256 determinístico del número de cuenta -- sostiene el UNIQUE y las búsquedas por igualdad sin exponer el valor original.';

COMMIT;
