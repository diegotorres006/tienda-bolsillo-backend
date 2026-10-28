-- ============================================================
-- MIGRACIÓN 111 - Cifrar nombre_titular y ci_ruc (cuentas bancarias)
-- ============================================================
-- Mismo tratamiento que numero_cuenta (migración 110), esta vez sobre
-- nombre_titular y ci_ruc de cuentas -- sin columna de hash porque nada en
-- el código filtra/busca por estos dos campos, solo hace falta poder
-- cifrar y descifrar (ver utils/crypto.py y models/Cuenta.py).
--
-- El valor cifrado se calcula en la aplicación (Python), no se puede
-- calcular desde SQL puro -- no hay forma de migrar en el lugar las filas
-- existentes. Mismo caso que la 110: son datos de testing interno, se
-- vacía la tabla en vez de migrarla (si la 110 ya corrió, `cuentas` ya
-- está vacía y esto es un no-op).
--
-- Es re-ejecutable: la limpieza en cascada solo corre si detecta que las
-- columnas viejas todavía existen (o sea, que esta migración no se
-- aplicó todavía).
-- ============================================================

BEGIN;

DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM information_schema.columns
         WHERE table_name = 'cuentas' AND column_name = 'nombre_titular'
    ) THEN
        UPDATE documentos SET cuenta_id = NULL WHERE cuenta_id IS NOT NULL;
        DELETE FROM transferencias;
        DELETE FROM cuentas;
    END IF;
END $$;

ALTER TABLE cuentas
    ADD COLUMN IF NOT EXISTS nombre_titular_encrypted VARCHAR(255);

ALTER TABLE cuentas
    ADD COLUMN IF NOT EXISTS ci_ruc_encrypted VARCHAR(100);

ALTER TABLE cuentas
    ALTER COLUMN nombre_titular_encrypted SET NOT NULL;

ALTER TABLE cuentas
    ALTER COLUMN ci_ruc_encrypted SET NOT NULL;

ALTER TABLE cuentas DROP COLUMN IF EXISTS nombre_titular;
ALTER TABLE cuentas DROP COLUMN IF EXISTS ci_ruc;

COMMENT ON COLUMN cuentas.nombre_titular_encrypted IS
    'AES-256-GCM (utils/crypto.py). Reemplaza a nombre_titular (texto plano) de antes de la migración 111.';
COMMENT ON COLUMN cuentas.ci_ruc_encrypted IS
    'AES-256-GCM (utils/crypto.py). Reemplaza a ci_ruc (texto plano) de antes de la migración 111.';

COMMIT;
