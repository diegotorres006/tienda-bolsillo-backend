-- ============================================================
-- MIGRACIÓN 109 - Hashear el código de reseteo de contraseña
-- ============================================================
-- password_resets guardaba el código de 6 dígitos en texto plano (code) y
-- además embebido sin cifrar dentro de un JWT (token) -- un JWT solo está
-- firmado, no cifrado, así que cualquiera con acceso de lectura a esta
-- tabla (un dump, un backup, un acceso indebido a la DB) tenía el código
-- de reseteo listo para usar directamente contra /reset-password, sin
-- necesitar ninguna clave. refresh_tokens ya resolvía este mismo problema
-- para las sesiones (token_hash, sha256) -- acá se hace equivalente, pero
-- con Argon2 (pwdlib) en vez de sha256 porque el código es de solo 6
-- dígitos (1 millón de combinaciones): un hash rápido como sha256 se
-- puede fuerza-bruta instantáneamente si se filtra, Argon2 es
-- deliberadamente lento para que eso no sea viable, igual que con las
-- contraseñas.
--
-- Las filas activas en el momento de correr esto pierden su código sin
-- terminar de usarse (son de corta vida, expiran en ~1h por
-- RESET_TOKEN_EXPIRE_MINUTES) y no se pueden migrar porque el hash Argon2
-- no se puede calcular desde SQL puro -- el usuario solo tiene que volver
-- a pedir un código nuevo. Es re-ejecutable: la limpieza de filas
-- viejas solo corre si detecta que la columna `token` todavía existe (o
-- sea, que esta migración no se aplicó todavía).
-- ============================================================

BEGIN;

DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM information_schema.columns
         WHERE table_name = 'password_resets' AND column_name = 'token'
    ) THEN
        DELETE FROM password_resets;
    END IF;
END $$;

ALTER TABLE password_resets
    ADD COLUMN IF NOT EXISTS code_hash VARCHAR(255);

ALTER TABLE password_resets
    ALTER COLUMN code_hash SET NOT NULL;

ALTER TABLE password_resets DROP COLUMN IF EXISTS token;
ALTER TABLE password_resets DROP COLUMN IF EXISTS code;

COMMENT ON COLUMN password_resets.code_hash IS
    'Hash Argon2 (pwdlib, mismo algoritmo que las contraseñas) del código de 6 dígitos. Reemplaza a las columnas token (JWT, no cifrado, legible sin clave) y code (texto plano) de antes de la migración 109.';

COMMIT;
