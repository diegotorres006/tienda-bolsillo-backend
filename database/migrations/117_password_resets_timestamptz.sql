-- ============================================================
-- MIGRACIÓN 117 - Unificar password_resets a TIMESTAMPTZ (DEF-01)
-- ============================================================
-- password_resets almacenaba TIMESTAMP WITHOUT TIME ZONE mientras
-- get_token_expiration() generaba datetime.now(UTC) y is_expired()
-- comparaba contra datetime.now() en America/Guayaquil (UTC-5),
-- provocando expiración inmediata (400 "El codigo ha expirado").

BEGIN;

-- Invalidar códigos activos generados con el formato anterior incoherente.
UPDATE password_resets
SET estado = 'INACTIVO', updated_at = NOW()
WHERE estado = 'ACTIVO' AND used_at IS NULL;

ALTER TABLE password_resets
    ALTER COLUMN expires_at TYPE TIMESTAMPTZ USING (expires_at AT TIME ZONE 'America/Guayaquil'),
    ALTER COLUMN used_at TYPE TIMESTAMPTZ USING (used_at AT TIME ZONE 'America/Guayaquil'),
    ALTER COLUMN created_at TYPE TIMESTAMPTZ USING (created_at AT TIME ZONE 'America/Guayaquil'),
    ALTER COLUMN updated_at TYPE TIMESTAMPTZ USING (updated_at AT TIME ZONE 'America/Guayaquil');

ALTER TABLE password_resets
    ALTER COLUMN created_at SET DEFAULT NOW(),
    ALTER COLUMN updated_at SET DEFAULT NOW();

COMMIT;
